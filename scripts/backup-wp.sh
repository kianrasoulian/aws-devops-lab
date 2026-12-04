#!/usr/bin/env bash
# Back up the WordPress database and files. Run ON the wp server.
# Usage: ./backup-wp.sh   (creates ~/backup/wp-db-DATE.sql and wp-files-DATE.tar.gz)
set -euo pipefail

DATE="$(date +%F)"
mkdir -p "$HOME/backup"
cd /opt/wordpress

# Step 1: dump the database (consistent snapshot, root password read inside the container)
docker compose exec -T db sh -c 'exec mariadb-dump -uroot -p"$MARIADB_ROOT_PASSWORD" --single-transaction wordpress' \
  > "$HOME/backup/wp-db-${DATE}.sql"

# Step 2: archive the WordPress volume (mounted read-only into a throwaway container)
docker run --rm -v wordpress_wp_data:/data:ro -v "$HOME/backup":/backup alpine \
  tar czf "/backup/wp-files-${DATE}.tar.gz" -C /data .

# Step 3: verify
ls -lh "$HOME/backup"
tail -2 "$HOME/backup/wp-db-${DATE}.sql"      # must end with "-- Dump completed"
tar tzf "$HOME/backup/wp-files-${DATE}.tar.gz" | head -5
echo "Copy the files off the server (scp) and never commit them: they contain user data."
