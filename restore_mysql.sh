#!/bin/bash

# MySQL backup restore script
# Usage: ./restore_mysql.sh [backup_file.sql]

# Load configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/mysql_config.conf"

# Check if config file exists
if [ ! -f "$CONFIG_FILE" ]; then
    echo "Error: Configuration file '$CONFIG_FILE' not found!"
    exit 1
fi

# Load variables from config file
source "$CONFIG_FILE"

# Default settings
MYSQL_CLIENT_IMAGE=${MYSQL_CLIENT_IMAGE:-"mysql:8.0"}
DOCKER_NETWORK=${DOCKER_NETWORK:-"bridge"}

# Validate required target variables
if [ -z "$TARGET_HOST" ] || [ -z "$TARGET_USER" ] || [ -z "$TARGET_PASSWORD" ] || [ -z "$TARGET_DATABASE" ]; then
    echo "Error: Required target variables not defined in config file!"
    echo "Check: TARGET_HOST, TARGET_USER, TARGET_PASSWORD, TARGET_DATABASE"
    exit 1
fi

USE_DOCKER=true

# Show usage
show_usage() {
    echo "Usage: $0 [backup_file.sql]"
    echo
    echo "Target: $TARGET_HOST:${TARGET_PORT:-3306} -> $TARGET_DATABASE"
    echo "If no file is specified, the most recent backup will be used."
    echo
    echo "Examples:"
    echo "  $0                                    # Use most recent backup"
    echo "  $0 backups/mydb_20240101_120000.sql   # Use specific file"
    echo "  $0 backups/mydb_20240101_120000.sql.gz # Use compressed file"
    echo
    echo "To change the target, edit the TARGET_* variables in mysql_config.conf"
    exit 1
}

# Find the most recent backup
find_latest_backup() {
    local backup_dir="$SCRIPT_DIR/${BACKUP_DIR:-./backups}"

    # Look for compressed files first, then plain files
    local latest_file=$(ls -t "$backup_dir"/${SOURCE_DATABASE}_*.sql.gz "$backup_dir"/${SOURCE_DATABASE}_*.sql 2>/dev/null | head -1)

    if [ -z "$latest_file" ]; then
        echo "No backup files found in $backup_dir"
        exit 1
    fi

    echo "$latest_file"
}

# Create database if it doesn't exist
create_database_if_not_exists() {
    local db_name="$1"

    echo "Checking if database '$db_name' exists..."

    if [ "$USE_DOCKER" = true ]; then
        DOCKER_CMD="docker run --rm -i --network=$DOCKER_NETWORK $MYSQL_CLIENT_IMAGE"

        echo "SHOW DATABASES LIKE '$db_name';" | $DOCKER_CMD mysql -h "$TARGET_HOST" -P "${TARGET_PORT:-3306}" -u "$TARGET_USER" ${TARGET_PASSWORD:+-p"$TARGET_PASSWORD"} 2>/dev/null | grep -q "$db_name"

        if [ $? -ne 0 ]; then
            echo "Database '$db_name' does not exist. Creating..."
            echo "CREATE DATABASE IF NOT EXISTS \`$db_name\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" | $DOCKER_CMD mysql -h "$TARGET_HOST" -P "${TARGET_PORT:-3306}" -u "$TARGET_USER" ${TARGET_PASSWORD:+-p"$TARGET_PASSWORD"}

            if [ $? -eq 0 ]; then
                echo "Database '$db_name' created successfully!"
            else
                echo "Error creating database '$db_name'!"
                echo "Check if the user has permissions to create databases."
                exit 1
            fi
        else
            echo "Database '$db_name' already exists."
        fi
    fi
}

# Determine which backup file to use
if [ $# -eq 0 ]; then
    BACKUP_FILE=$(find_latest_backup)
    echo "Using most recent backup: $BACKUP_FILE"
elif [ $# -eq 1 ]; then
    BACKUP_FILE="$1"
    if [ ! -f "$BACKUP_FILE" ]; then
        echo "Error: File '$BACKUP_FILE' not found!"
        exit 1
    fi
else
    show_usage
fi

# Check if file is compressed
IS_COMPRESSED=false
if [[ "$BACKUP_FILE" == *.gz ]]; then
    IS_COMPRESSED=true
fi

echo "=== Starting MySQL restore ==="
echo "Backup file: $BACKUP_FILE"
echo "Target host: $TARGET_HOST:${TARGET_PORT:-3306}"
echo "Target database: $TARGET_DATABASE"
echo

# Confirm before proceeding
read -p "WARNING: This operation will REPLACE all data in database '$TARGET_DATABASE'. Continue? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Operation cancelled."
    exit 1
fi

# Create database if it doesn't exist
create_database_if_not_exists "$TARGET_DATABASE"
echo

# Run restore
echo "Running restore..."

if [ "$USE_DOCKER" = true ]; then
    DOCKER_CMD="docker run --rm -i"

    # Add volume for local file
    if [[ "$BACKUP_FILE" == /* ]]; then
        # Absolute path
        DOCKER_CMD="$DOCKER_CMD -v $(dirname $BACKUP_FILE):$(dirname $BACKUP_FILE)"
        CONTAINER_FILE="$BACKUP_FILE"
    else
        # Relative path
        DOCKER_CMD="$DOCKER_CMD -v $SCRIPT_DIR:$SCRIPT_DIR -w $SCRIPT_DIR"
        CONTAINER_FILE="$BACKUP_FILE"
    fi

    DOCKER_CMD="$DOCKER_CMD --network=$DOCKER_NETWORK $MYSQL_CLIENT_IMAGE"

    if [ "$IS_COMPRESSED" = true ]; then
        # Compressed file
        gunzip -c "$BACKUP_FILE" | $DOCKER_CMD mysql -h "$TARGET_HOST" -P "${TARGET_PORT:-3306}" -u "$TARGET_USER" ${TARGET_PASSWORD:+-p"$TARGET_PASSWORD"} "$TARGET_DATABASE"
        RESTORE_EXIT_CODE=${PIPESTATUS[1]}

        # Check if decompression failed
        if [ ${PIPESTATUS[0]} -ne 0 ]; then
            echo "Error decompressing file!"
            RESTORE_EXIT_CODE=1
        fi
    else
        # Plain file
        $DOCKER_CMD mysql -h "$TARGET_HOST" -P "${TARGET_PORT:-3306}" -u "$TARGET_USER" ${TARGET_PASSWORD:+-p"$TARGET_PASSWORD"} "$TARGET_DATABASE" < "$CONTAINER_FILE"
        RESTORE_EXIT_CODE=$?
    fi
fi

# Check result
if [ $RESTORE_EXIT_CODE -eq 0 ]; then
    echo
    echo "Restore completed successfully!"
    echo "Database '$TARGET_DATABASE' was restored from: $BACKUP_FILE"
    echo "Target: $TARGET_HOST:${TARGET_PORT:-3306}"
else
    echo
    echo "Restore failed!"
    echo "Check the target server settings ($TARGET_HOST:${TARGET_PORT:-3306})."
    echo "Make sure the server is reachable and the credentials are correct."
    exit 1
fi

echo
echo "=== Restore finished ==="
