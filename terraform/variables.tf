variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "my_ip_cidr" {
  type        = string
  description = "Your public IP as x.x.x.x/32. Only this address may reach SSH from the internet."
}

variable "public_key_path" {
  type        = string
  default     = "~/.ssh/lab-key.pub"
  description = "Public half of the SSH key pair used for all servers."
}

variable "base_domain" {
  type        = string
  description = "Domain you control, e.g. example.com. Services live on wp./gitlab./nexus./registry./grafana. subdomains."
}

variable "acme_email" {
  type        = string
  description = "Email for Let's Encrypt expiry notices."
}

variable "wp_instance_type" {
  type    = string
  default = "t3.small"
}

variable "wp_eip_allocation_id" {
  type        = string
  description = "Allocation ID (eipalloc-...) of a pre-allocated Elastic IP for the WordPress server."
}

variable "servers" {
  description = "Extra servers created with for_each (GitLab and tools)."
  type = map(object({
    instance_type     = string
    volume_size       = number
    swap_gb           = number
    eip_allocation_id = string
  }))
}
