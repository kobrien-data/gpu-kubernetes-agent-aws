variable "cluster_name" {
  description = "Name of the EKS cluster; used for resource names and the kubernetes.io/cluster tags."
  type        = string
  default     = "gpu-k8s-agent"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "az_count" {
  description = "Number of Availability Zones to spread subnets across. EKS requires at least 2."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2
    error_message = "az_count must be at least 2 (EKS control plane requires two AZs)."
  }
}

variable "region" {
  description = "AWS region to deploy the cluster into."
  type        = string
  default     = "us-east-1"
}

variable "system_instance_type" {
  description = "Instance type for the always-on system node group."
  type        = string
  default     = "t3.medium"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS control plane. Verify it is a currently supported EKS version before applying."
  type        = string
  default     = "1.31"
}

variable "gpu_instance_type" {
  description = "Instance type for the GPU node group (e.g. g4dn.xlarge = 1x NVIDIA T4)."
  type        = string
  default     = "g4dn.xlarge"
}

