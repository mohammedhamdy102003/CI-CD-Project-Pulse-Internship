variable "region" {
    description = "AWS region to deploy resources"
    type        = string
    default     = "us-east-1"
}
variable "project_name" {
    description = "Name of the project for tagging resources"
    type        = string
    default     = "boutique"
}
variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.xlarge"
}
variable "volume_size" {
  description = "Root EBS volume size in GiB"
  type        = number
  default     = 40
}
variable "key_name" {
  description = "Name of an existing EC2 key pair"
  type        = string
}

