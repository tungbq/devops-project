variable "name" {
  description = "Short name used to prefix every resource"
  type        = string
  default     = "web-app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,18}$", var.name))
    error_message = "Use 2 to 19 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "environment" {
  type    = string
  default = "staging"

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "region" {
  type    = string
  default = "ap-southeast-1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "container_image" {
  description = "Image to run. It must listen on container_port"
  type        = string
  default     = "public.ecr.aws/nginx/nginx-unprivileged:stable-alpine"
}

variable "container_port" {
  type    = number
  default = 8080
}

variable "certificate_arn" {
  description = "ACM certificate. When set, the site is served over HTTPS and HTTP redirects to it"
  type        = string
  default     = ""
}

variable "min_tasks" {
  type    = number
  default = 2
}

variable "max_tasks" {
  type    = number
  default = 6
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_password_version" {
  description = "Increase by one to set a new database password and restart the app with it"
  type        = number
  default     = 1
}

variable "alarm_email" {
  description = "Address that receives alarms. Empty means no subscription"
  type        = string
  default     = ""
}
