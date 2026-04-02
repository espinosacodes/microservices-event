variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "vpc_name" {
  description = "Name of the VPC"
  type        = string
}

variable "subnet_cidr" {
  description = "CIDR for the subnet"
  type        = string
}

variable "pods_cidr" {
  description = "Secondary CIDR for pods"
  type        = string
}

variable "services_cidr" {
  description = "Secondary CIDR for services"
  type        = string
}
