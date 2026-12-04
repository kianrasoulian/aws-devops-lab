# Lab helpers: lab-status, lab-start, lab-stop
# Add to your shell:  echo '[ -f ~/aws-devops-lab/scripts/lab.sh ] && source ~/aws-devops-lab/scripts/lab.sh' >> ~/.zshrc
#
# Settings (override before sourcing if yours differ):
LAB_PROFILE="${LAB_PROFILE:-lab}"
LAB_REGION="${LAB_REGION:-eu-central-1}"
LAB_NAMES="${LAB_NAMES:-gitlab,tools,wp-lab}"   # EC2 "Name" tags
LAB_KEY="${LAB_KEY:-$HOME/.ssh/lab-key}"
LAB_DOMAIN="${LAB_DOMAIN:-example.com}"

_lab_aws() { aws --profile "$LAB_PROFILE" --region "$LAB_REGION" "$@"; }

# $1 = instance state (running | stopped); prints instance IDs
_lab_ids() {
  _lab_aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$LAB_NAMES" "Name=instance-state-name,Values=$1" \
    --query 'Reservations[].Instances[].InstanceId' --output text
}

# $1 = instance Name tag; prints its public IP while running
_lab_ip() {
  _lab_aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$1" "Name=instance-state-name,Values=running" \
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text
}

# After "docker compose stop" the containers do not restart by themselves
# (restart: unless-stopped), so lab-start brings every stack up again.
_lab_up_containers() {
  local pair name dir ip i
  for pair in tools:/opt/tools wp-lab:/opt/wordpress gitlab:/opt/gitlab; do
    name=${pair%%:*}
    dir=${pair#*:}
    ip=$(_lab_ip "$name")
    if [ -z "$ip" ] || [ "$ip" = "None" ]; then
      continue
    fi
    echo "Starting containers on $name ..."
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
      if ssh -i "$LAB_KEY" -o ConnectTimeout=5 -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
           ubuntu@"$ip" "cd $dir && docker compose up -d"; then
        break
      fi
      sleep 10
    done
  done
}

lab-status() {
  _lab_aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$LAB_NAMES" \
    --query 'Reservations[].Instances[].{Name:Tags[?Key==`Name`]|[0].Value,State:State.Name,Type:InstanceType,PublicIP:PublicIpAddress,PrivateIP:PrivateIpAddress}' \
    --output table

  _lab_aws ec2 describe-addresses \
    --query 'Addresses[].{Name:Tags[?Key==`Name`]|[0].Value,IP:PublicIp,Instance:InstanceId}' \
    --output table

  local rate
  rate=$(_lab_aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=$LAB_NAMES" "Name=instance-state-name,Values=running" \
    --query 'Reservations[].Instances[].InstanceType' --output text | tr '\t' '\n' | \
    awk '$1=="t3.small"{s+=0.0240} $1=="t3.medium"{s+=0.0480} $1=="t3.large"{s+=0.0960} END{printf "%.4f", s}')
  echo "Running instances: ~\$${rate}/hour (EC2 compute only, approximate prices)"
  echo "Always-on costs (EBS 80 GB + 3 Elastic IPs): ~\$0.61/day"
}

lab-start() {
  local ids
  ids=($(_lab_ids stopped))
  if [ ${#ids[@]} -eq 0 ]; then
    echo "Nothing to start."
    lab-status
    return 0
  fi
  _lab_aws ec2 start-instances --instance-ids "${ids[@]}" \
    --query 'StartingInstances[].[InstanceId,CurrentState.Name]' --output text
  echo "Waiting until running ..."
  _lab_aws ec2 wait instance-running --instance-ids "${ids[@]}"
  _lab_up_containers
  lab-status
  echo
  echo "GitLab needs several minutes to become healthy:"
  echo "  https://gitlab.${LAB_DOMAIN}  https://nexus.${LAB_DOMAIN}  https://grafana.${LAB_DOMAIN}  https://wp.${LAB_DOMAIN}"
}

lab-stop() {
  local pair name rest dir secs ip ids

  # 1. Stop containers gracefully (name:directory:timeout-seconds)
  for pair in gitlab:/opt/gitlab:120 tools:/opt/tools:60 wp-lab:/opt/wordpress:30; do
    name=${pair%%:*}
    rest=${pair#*:}
    dir=${rest%%:*}
    secs=${rest##*:}
    ip=$(_lab_ip "$name")
    if [ -n "$ip" ] && [ "$ip" != "None" ]; then
      echo "Stopping containers on $name ..."
      ssh -i "$LAB_KEY" -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
        ubuntu@"$ip" "cd $dir && docker compose stop -t $secs" \
        || echo "  (skipped: $name not reachable over SSH)"
    fi
  done

  # 2. Stop the instances and wait for completion
  ids=($(_lab_ids running))
  if [ ${#ids[@]} -eq 0 ]; then
    echo "Nothing running."
    lab-status
    return 0
  fi
  _lab_aws ec2 stop-instances --instance-ids "${ids[@]}" \
    --query 'StoppingInstances[].[InstanceId,CurrentState.Name]' --output text
  echo "Waiting until stopped ..."
  _lab_aws ec2 wait instance-stopped --instance-ids "${ids[@]}"
  lab-status
}
