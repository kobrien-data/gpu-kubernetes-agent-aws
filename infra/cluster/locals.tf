locals {
  # Single source of truth for the cluster name, reused in outputs.
  cluster_name = aws_eks_cluster.main.name

  # Applied to every AWS resource via the provider's default_tags block.
  tags = {
    Project   = var.cluster_name
    ManagedBy = "terraform"
    Stack     = "cluster"
  }
}
