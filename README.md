# MySQL Dump

Bash scripts to backup and restore MySQL databases using Docker.

## Files

- `backup_mysql.sh` - Backup script
- `restore_mysql.sh` - Restore script
- `mysql_config.conf` - Configuration file (you must create this)
- `mysql_config.example.conf` - Configuration template

## Initial Setup

### 1. Copy and configure credentials

```bash
cp mysql_config.example.conf mysql_config.conf
nano mysql_config.conf
```

### 2. Configure mysql_config.conf

```bash
# === SOURCE SERVER (for backup) ===
SOURCE_HOST="your_host"
SOURCE_PORT="3306"
SOURCE_USER="your_user"
SOURCE_PASSWORD="your_password"
SOURCE_DATABASE="your_database"

# === TARGET SERVER (for restore) ===
TARGET_HOST="your_target_host"
TARGET_PORT="3306"
TARGET_USER="your_target_user"
TARGET_PASSWORD="your_target_password"
TARGET_DATABASE="your_target_database"

# === OPTIONAL SETTINGS ===
BACKUP_DIR="./backups"
COMPRESS_BACKUP="true"
KEEP_BACKUPS="7"
```

### 3. Set execution permissions

```bash
chmod +x backup_mysql.sh restore_mysql.sh
```

### 4. Protect config file

```bash
chmod 600 mysql_config.conf
```

## Usage

### Backup

```bash
# Simple backup
./backup_mysql.sh

# Output file: backups/dbname_YYYYMMDD_HHMMSS.sql
```

### Restore

```bash
# Use most recent backup
./restore_mysql.sh

# Use specific file
./restore_mysql.sh backups/mydb_20240101_120000.sql

# Use compressed file
./restore_mysql.sh backups/mydb_20240101_120000.sql.gz
```

## Docker Networks

If your local MySQL is in a specific Docker network:

```bash
# In mysql_config.conf
DOCKER_NETWORK="my_docker_network"
```

To find your MySQL container's network:

```bash
docker network ls
docker inspect mysql_container_name | grep NetworkMode
```

## Automation with Cron

For automatic daily backups at 2 AM:

```bash
crontab -e

# Add line
0 2 * * * /full/path/to/backup_mysql.sh > /path/to/logs/backup.log 2>&1
```

## Troubleshooting

### Docker errors

- Make sure Docker is running
- Check if the MySQL image is available: `docker pull mysql:8.0`
- Check available networks: `docker network ls`

### Cannot connect to local MySQL

- Make sure the MySQL container is running
- Check network settings
- Test connection manually:
  ```bash
  docker run --rm -it mysql:8.0 mysql -h host.docker.internal -u root -p
  ```

### macOS-specific issues

- **`zcat` not found**: The script uses `gunzip -c` automatically on macOS
- **Docker connection error**: Use `host.docker.internal` as the host
- **Permissions**: Make sure scripts are executable:
  ```bash
  chmod +x backup_mysql.sh restore_mysql.sh
  chmod 600 mysql_config.conf
  ```

### Restore not working

- **Database doesn't exist**: The script creates it automatically
- **Stale data**: Drop the database before restoring:
  ```bash
  docker exec -it container_name mysql -u root -p -e "DROP DATABASE IF EXISTS db_name;"
  docker exec -it container_name mysql -u root -p -e "CREATE DATABASE db_name DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
  ./restore_mysql.sh
  ```
- **Permission error**: Check if the user has permissions to create/alter tables
- **Corrupted file**: Test the file manually:
  ```bash
  gunzip -c backup.sql.gz | head -20
  ```

## Security

- **NEVER** commit `mysql_config.conf` to Git
- Keep restrictive permissions (600) on the config file
- Use strong passwords
- Configure IP whitelists on the server when possible

## Script Features

### backup_mysql.sh

- Full backup with triggers and procedures
- Optional automatic compression
- Backup rotation (keep N most recent)
- Integrity check
- Docker isolation

### restore_mysql.sh

- Compressed file support
- Automatic detection of most recent backup
- Confirmation prompt before restoring
- Automatic database creation if it doesn't exist
- Error checking
