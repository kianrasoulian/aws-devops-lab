#!/usr/bin/env bash
# Copy a Compose stack to a server and start it.
#
# Usage: ./deploy-stack.sh <tools|gitlab> <server-ip> [ssh-key]
# Example: ./deploy-stack.sh tools 198.51.100.20 ~/.ssh/lab-key
set -euo pipefail

STACK="${1:?stack name (tools|gitlab)}"
HOST="${2:?server IP}"
KEY="${3:-$HOME/.ssh/lab-key}"
SRC="$(cd "$(dirname "$0")/../stacks/${STACK}" && pwd)"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=accept-new "ubuntu@${HOST}")

# Step 1: wait until cloud-init has installed Docker (a fresh server needs a few minutes)
"${SSH[@]}" "cloud-init status --wait >/dev/null"

# Step 2: copy the stack files (never .env; it holds secrets and lives only on the server)
tar -C "$SRC" --exclude='.env' -cf - . | "${SSH[@]}" "tar -C /opt/${STACK} -xf -"

# Step 3: create .env from the example the first time, then stop so you can edit it
if ! "${SSH[@]}" "test -f /opt/${STACK}/.env"; then
  "${SSH[@]}" "cp /opt/${STACK}/.env.example /opt/${STACK}/.env && chmod 600 /opt/${STACK}/.env"
  echo "Created /opt/${STACK}/.env from the example."
  echo "Edit it on the server (DOMAIN, ACME_EMAIL, passwords), then run this script again."
  exit 0
fi

# Step 4: start (or update) the containers
"${SSH[@]}" "cd /opt/${STACK} && docker compose up -d && docker compose ps"
