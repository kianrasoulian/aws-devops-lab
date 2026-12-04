#!/usr/bin/env bash
# Allocate the Elastic IPs once, outside Terraform, so the public IPs (and DNS
# records) survive "terraform destroy" and re-creation of the servers.
#
# Usage: AWS_PROFILE=lab ./allocate-eips.sh [region]
set -euo pipefail

REGION="${1:-eu-central-1}"

# Step 1: one Elastic IP per public server, tagged so you can recognise it later
for NAME in lab-wp lab-gitlab lab-tools; do
  # Step 2: allocate it and keep only "AllocationId PublicIp"
  OUT="$(aws ec2 allocate-address --domain vpc --region "$REGION" \
    --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=${NAME}}]" \
    --query '[AllocationId,PublicIp]' --output text)"
  # Step 3: print it in a form you can paste into terraform.tfvars
  echo "${NAME}: ${OUT}"
done

# Step 4: remind about the cost (an allocated EIP is billed even when idle)
echo
echo "Copy the eipalloc-... IDs into terraform/terraform.tfvars."
echo "Each EIP costs about \$0.005/hour even while the server is stopped."
