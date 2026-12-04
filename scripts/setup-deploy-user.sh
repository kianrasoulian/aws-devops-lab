#!/usr/bin/env bash
# Prepare the WordPress server for CI deployments. Run ON the wp server as a
# user with sudo, from the repository's scripts/ directory.
#
# Usage: ./setup-deploy-user.sh <ci-public-key-file> <registry-host> <initial-image-tag>
# Example: ./setup-deploy-user.sh ~/ci-deploy.pub registry.example.com 0.1.0
#
# What it builds: a "deploy" user whose SSH key can run ONE script
# (plugin-deploy) with four actions: deploy, confirm, rollback, status.
set -euo pipefail

PUBKEY_FILE="${1:?path to the CI public key (ci-deploy.pub)}"
REGISTRY_HOST="${2:?registry host, e.g. registry.example.com}"
TAG="${3:?an image tag that already exists in the registry, e.g. 0.1.0}"
HERE="$(cd "$(dirname "$0")" && pwd)"

# Step 1: create the unprivileged deploy user (no password) and its .ssh directory
id deploy >/dev/null 2>&1 || sudo adduser --disabled-password --gecos "" deploy
sudo install -d -m 700 -o deploy -g deploy /home/deploy/.ssh

# Step 2: install the deploy script (root-owned, so "deploy" cannot edit it) and its config
sudo install -m 755 -o root -g root "$HERE/plugin-deploy" /usr/local/bin/plugin-deploy
echo "REGISTRY_HOST=${REGISTRY_HOST}" | sudo tee /etc/plugin-deploy.conf >/dev/null
sudo chmod 644 /etc/plugin-deploy.conf

# Step 3: allow "deploy" to run exactly that script as root, nothing else
echo 'deploy ALL=(root) NOPASSWD: /usr/local/bin/plugin-deploy' | sudo tee /etc/sudoers.d/deploy >/dev/null
sudo chmod 440 /etc/sudoers.d/deploy
sudo visudo -cf /etc/sudoers.d/deploy       # syntax check: a broken sudoers file locks you out

# Step 4: authorize the CI key with restrictions (forced command, no pty, no forwarding)
KEY="$(cat "$PUBKEY_FILE")"
echo "restrict,command=\"/usr/local/bin/plugin-deploy\" ${KEY}" | sudo tee /home/deploy/.ssh/authorized_keys >/dev/null
sudo chown deploy:deploy /home/deploy/.ssh/authorized_keys
sudo chmod 600 /home/deploy/.ssh/authorized_keys

# Step 5: log in to the registry as root with the READ-ONLY user (the deploy script runs as root)
read -rsp "Password of the registry read-only user (wp-puller): " PW; echo
printf '%s' "$PW" | sudo docker login "$REGISTRY_HOST" -u wp-puller --password-stdin
unset PW
sudo docker pull "${REGISTRY_HOST}/mirror-sync-wp:${TAG}"

# Step 6: switch docker-compose.yml from the stock WordPress image to the custom one (once)
cd /opt/wordpress
if ! grep -q 'mirror-sync-wp' docker-compose.yml; then
  cp docker-compose.yml docker-compose.yml.bak
  cp .env .env.bak
  sed -i "s|image: wordpress:php8.3-apache|image: ${REGISTRY_HOST}/mirror-sync-wp:\${WP_IMAGE_TAG}|" docker-compose.yml
fi

# Step 7: keep exactly one WP_IMAGE_TAG line in .env
sed -i '/^WP_IMAGE_TAG=/d' .env
echo "WP_IMAGE_TAG=${TAG}" >> .env

# Step 8: start the custom image and record it as the first known-good version
sudo docker compose up -d wordpress
sudo install -d /opt/plugin-deploy
echo "$TAG" | sudo tee /opt/plugin-deploy/last_good >/dev/null
echo "Done. Test from your workstation: ssh -i <ci-key> deploy@<wp-ip> status"
