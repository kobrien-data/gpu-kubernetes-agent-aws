# NETWORKING
output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.main.id
}

# only needed if using NAT
# output "private_subnet_ids" {
#   description = "Private subnet IDs. EKS node groups launch here."
#   value       = aws_subnet.private[*].id
# }

output "public_subnet_ids" {
  description = "Public subnet IDs. Load balancers are placed here."
  value       = aws_subnet.public[*].id
}

# CLUSTER CONNECTION (kubeconfig/providers)
output "cluster_name" {
  description = "Name of EKS cluster"
  value       = local.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint."
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_certificate_authority" {
  description = "Base64 cluster CA cert, for building a kubeconfig or k8s provider."
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

output "cluster_version" {
  description = "Kubernetes version running on the control plane."
  value       = aws_eks_cluster.main.version
}

# OIDC/IRSA
output "oidc_provider_arn" {
  description = "IAM OIDC provider ARN, for building further IRSA roles."
  value       = aws_iam_openid_connect_provider.oidc.arn
}

#IAM ROLE ARNS CONSUMED BY HELM INSTALLS (SERVICE ACCOUNT ANNOTATIONS)
output "ebs_csi_role_arn" {
  description = "IRSA role ARN for the aws-ebs-csi-driver service account."
  value       = aws_iam_role.ebs_csi.arn
}

output "cluster_autoscaler_role_arn" {
  description = "IRSA role ARN for the cluster-autoscaler service account."
  value       = aws_iam_role.cluster_autoscaler.arn
}

# NODE GROUPS
output "gpu_node_group_name" {
  description = "Name of the GPU node group."
  value       = aws_eks_node_group.gpu.node_group_name
}

output "system_node_group_name" {
  description = "Name of the system node group."
  value       = aws_eks_node_group.system.node_group_name
}

# CONVENIENCE
output "update_kubeconfig_command" {
  description = "Ready-to-run command to configure kubectl for this cluster."
  value       = "aws eks update-kubeconfig --name ${local.cluster_name} --region ${var.region}"
}