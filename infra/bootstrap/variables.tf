variable "region" {
  description = "AWS region to create the remote state bucket in."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name, used as a prefix for resource names and tags."
  type        = string
  default     = "gpu-k8s-agent"
}

variable "state_bucket_name" {
  description = <<-EOT
    Optional explicit name for the Terraform state bucket. S3 bucket names are
    globally unique, so if left null a name is derived from the project and the
    AWS account ID. Set this if you want a fixed, human-chosen name.
  EOT
  type        = string
  default     = null
}

variable "tags" {
  description = "Extra tags applied to all resources (merged with the defaults)."
  type        = map(string)
  default     = {}
}
