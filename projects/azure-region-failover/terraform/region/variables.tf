variable "key" {
  type = string
}

variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "address_space" {
  description = "Must not overlap with the other region"
  type        = string
}

variable "container_image" {
  type = string
}

variable "database_size" {
  type = string
}

variable "copy_of" {
  description = "Server to copy. Leave empty for the region that accepts writes first"
  type        = string
  default     = null
}

variable "server_names" {
  type = object({ own = string, other = string })
}

variable "write_host" {
  type = string
}

variable "private_dns_zone_id" {
  type = string
}

variable "tenant_id" {
  type = string
}

variable "tags" {
  type = map(string)
}
