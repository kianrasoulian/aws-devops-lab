output "wp" {
  value = {
    ip       = data.aws_eip.wp.public_ip
    site_url = "https://${local.wp_fqdn}"
    ssh      = "ssh -i ~/.ssh/lab-key ubuntu@${data.aws_eip.wp.public_ip}"
  }
}

output "servers" {
  value = {
    for name, inst in aws_instance.servers :
    name => {
      ip  = data.aws_eip.servers[name].public_ip
      ssh = "ssh -i ~/.ssh/lab-key ubuntu@${data.aws_eip.servers[name].public_ip}"
    }
  }
}

# Needed for the Prometheus scrape targets (see scripts/render-prometheus.sh)
output "private_ips" {
  value = merge(
    { for name, inst in aws_instance.servers : name => inst.private_ip },
    { wp = aws_instance.wp.private_ip }
  )
}

output "dns_records" {
  description = "Create these A records at your DNS provider."
  value = merge(
    { "wp.${var.base_domain}" = data.aws_eip.wp.public_ip },
    { "gitlab.${var.base_domain}" = data.aws_eip.servers["gitlab"].public_ip },
    {
      "nexus.${var.base_domain}"    = data.aws_eip.servers["tools"].public_ip
      "registry.${var.base_domain}" = data.aws_eip.servers["tools"].public_ip
      "grafana.${var.base_domain}"  = data.aws_eip.servers["tools"].public_ip
    }
  )
}
