#!/bin/bash

# MySQL backup script using Docker
# Usage: ./backup_mysql.sh

# Load configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/mysql_config.conf"

# Check if config file exists
if [ ! -f "$CONFIG_FILE" ]; then
    echo "Error: Configuration file '$CONFIG_FILE' not found!"
    echo "Create the file with the required credentials."
    exit 1
fi

# Load variables from config file
source "$CONFIG_FILE"

# Validate required variables
if [ -z "$SOURCE_HOST" ] || [ -z "$SOURCE_USER" ] || [ -z "$SOURCE_PASSWORD" ] || [ -z "$SOURCE_DATABASE" ]; then
    echo "Error: Required variables not defined in config file!"
    echo "Check: SOURCE_HOST, SOURCE_USER, SOURCE_PASSWORD, SOURCE_DATABASE"
    exit 1
fi

# Default settings (can be overridden in config file)
BACKUP_DIR=${BACKUP_DIR:-"./backups"}
MYSQL_CLIENT_IMAGE=${MYSQL_CLIENT_IMAGE:-"mysql:8.0"}
DOCKER_NETWORK=${DOCKER_NETWORK:-"bridge"}

# Create backup directory if it doesn't exist
mkdir -p "$BACKUP_DIR"

# Generate timestamp for the file
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_FILE="$BACKUP_DIR/${SOURCE_DATABASE}_${TIMESTAMP}.sql"

echo "=== Starting MySQL backup ==="
echo "Source host: $SOURCE_HOST:${SOURCE_PORT:-3306}"
echo "Database: $SOURCE_DATABASE"
echo "Output file: $BACKUP_FILE"
echo

# Run mysqldump via Docker
echo "Running mysqldump..."
docker run --rm \
    --network="$DOCKER_NETWORK" \
    -v "$SCRIPT_DIR/$BACKUP_DIR:/backup" \
    "$MYSQL_CLIENT_IMAGE" \
    mysqldump \
    -h "$SOURCE_HOST" \
    -P "${SOURCE_PORT:-3306}" \
    -u "$SOURCE_USER" \
    -p"$SOURCE_PASSWORD" \
    --single-transaction \
    --routines \
    --triggers \
    --lock-tables=false \
    --column-statistics=0 \
    "$SOURCE_DATABASE" > "$BACKUP_FILE"

# Check if backup was created successfully
if [ $? -eq 0 ] && [ -s "$BACKUP_FILE" ]; then
    BACKUP_SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
    echo
    echo "Backup completed successfully!"
    echo "File: $BACKUP_FILE"
    echo "Size: $BACKUP_SIZE"

    # Optional: Compress the file
    if [ "$COMPRESS_BACKUP" = "true" ]; then
        echo "Compressing backup..."
        gzip "$BACKUP_FILE"
        COMPRESSED_FILE="${BACKUP_FILE}.gz"
        COMPRESSED_SIZE=$(du -h "$COMPRESSED_FILE" | cut -f1)
        echo "Compressed file: $COMPRESSED_FILE ($COMPRESSED_SIZE)"
    fi

    # Optional: Clean up old backups
    if [ -n "$KEEP_BACKUPS" ] && [ "$KEEP_BACKUPS" -gt 0 ]; then
        echo "Keeping only the $KEEP_BACKUPS most recent backups..."
        if [ "$COMPRESS_BACKUP" = "true" ]; then
            ls -t "$BACKUP_DIR"/${SOURCE_DATABASE}_*.sql.gz 2>/dev/null | tail -n +$((KEEP_BACKUPS + 1)) | xargs -r rm
        else
            ls -t "$BACKUP_DIR"/${SOURCE_DATABASE}_*.sql 2>/dev/null | tail -n +$((KEEP_BACKUPS + 1)) | xargs -r rm
        fi
    fi

else
    echo
    echo "Error creating backup!"
    echo "Check credentials and server connectivity."
    # Remove empty file if it exists
    [ -f "$BACKUP_FILE" ] && rm "$BACKUP_FILE"
    exit 1
fi

echo
echo "=== Backup finished ==="
