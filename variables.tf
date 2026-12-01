variable "location" {
  description = "Azure region"
  type        = string
  default     = "francecentral"
}

variable "name_prefix" {
  description = "Prefix for all resource names"
  type        = string
  default     = "copyparty-jan"
}

variable "share_quota_gb" {
  description = "Azure Files share quota in GB"
  type        = number
  default     = 100
}

variable "container_image" {
  description = "Container image for copyparty"
  type        = string
  default     = "copyparty/ac:latest"
}

variable "container_port" {
  description = "Container port for copyparty HTTP"
  type        = number
  default     = 3923
}

variable "password_length" {
  description = "Length of auto-generated passwords"
  type        = number
  default     = 24
}
