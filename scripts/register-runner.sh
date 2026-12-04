#!/usr/bin/env bash
# Register a GitLab Runner (docker executor) on the tools server.
# Run it ON the tools server, inside /opt/tools.
#
# Before: in GitLab create a project runner (Settings > CI/CD > Runners > New
# project runner) and copy the authentication token (glrt-...).
set -euo pipefail

# Step 1: load DOMAIN from the stack's .env
set -a; . ./.env; set +a

# Step 2: read the token without echoing it and without storing it in shell history
read -rsp "Runner authentication token: " RUNNER_TOKEN
echo

# Step 3: register; the config is saved in the runner_config volume
docker compose exec gitlab-runner gitlab-runner register \
  --non-interactive \
  --url "https://gitlab.${DOMAIN}" \
  --token "$RUNNER_TOKEN" \
  --executor docker \
  --docker-image alpine:3.20 \
  --docker-memory 1g \
  --docker-pull-policy if-not-present \
  --description tools-docker

# Step 4: forget the token
unset RUNNER_TOKEN

# Step 5: give the job containers access to the host Docker (needed by the image job)
docker compose exec -T gitlab-runner sed -i \
  's|volumes = \["/cache"\]|volumes = ["/var/run/docker.sock:/var/run/docker.sock", "/cache"]|' \
  /etc/gitlab-runner/config.toml
docker compose exec -T gitlab-runner grep -n 'volumes' /etc/gitlab-runner/config.toml
echo "Done. The Runner re-reads its config automatically."
