#!/usr/bin/env bash
# Fill the private IPs of the GitLab and WordPress servers into prometheus.yml
# and copy the result to the tools server.
#
# Usage: ./render-prometheus.sh <tools-public-ip> [ssh-key]
# Run from the repository root after "terraform apply".
set -euo pipefail

HOST="${1:?tools server public IP}"
KEY="${2:-$HOME/.ssh/lab-key}"

# Step 1: read the private IPs from Terraform (JSON output, parsed with jq)
GITLAB_IP="$(terraform -chdir=terraform output -json private_ips | jq -r '.gitlab')"
WP_IP="$(terraform -chdir=terraform output -json private_ips | jq -r '.wp')"

# Step 2: replace the placeholders in the template
sed -e "s/<GITLAB_PRIVATE_IP>/${GITLAB_IP}/g" \
    -e "s/<WP_PRIVATE_IP>/${WP_IP}/g" \
    stacks/tools/prometheus/prometheus.yml > /tmp/prometheus.rendered.yml

# Step 3: upload it
scp -i "$KEY" /tmp/prometheus.rendered.yml "ubuntu@${HOST}:/opt/tools/prometheus/prometheus.yml"

# Step 4: ask Prometheus to reload its configuration (SIGHUP, no restart needed)
ssh -i "$KEY" "ubuntu@${HOST}" "cd /opt/tools && docker compose kill -s SIGHUP prometheus"
echo "Prometheus reloaded with GITLAB=${GITLAB_IP} WP=${WP_IP}"
