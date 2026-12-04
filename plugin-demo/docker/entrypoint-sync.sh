#!/bin/bash
# Copies the plugin that is baked into the image into the WordPress volume,
# then hands over to the official WordPress entrypoint.
set -euo pipefail

SRC=/usr/src/mirror-sync
DEST=/var/www/html/wp-content/plugins/mirror-sync

if [ -d /var/www/html/wp-content/plugins ]; then
  rm -rf "$DEST"
  cp -a "$SRC" "$DEST"
  echo "mirror-sync synced from image"
else
  echo "plugins dir missing (fresh volume): plugin is synced on the next container start"
fi

exec docker-entrypoint.sh "$@"
