resource "aws_eks_node_group" "gpu" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "gpu"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = aws_subnet.public[*].id
  # only use for NAT
  # subnet_ids = aws_subnet.private[*].id

  ami_type       = "AL2023_x86_64_NVIDIA"
  instance_types = [var.gpu_instance_type]
  capacity_type  = "ON_DEMAND"
  disk_size      = 100

  scaling_config {
    desired_size = 1
    min_size     = 1 # scales to 0 when idle
    max_size     = 1
  }

  # keep non-GPU pods off GPU nodes
  taint {
    key    = "nvidia.com/gpu"
    value  = "true"
    effect = "NO_SCHEDULE"
  }

  labels = { "workload" = "gpu" }

  tags = {
    # lets the autoscaler model a scaled to 0 GPU node's capacity/labels/taints
    "k8s.io/cluster-autoscaler/node-template/resources/nvidia.com/gpu" = "1"
    "k8s.io/cluster-autoscaler/node-template/label/workload"           = "gpu"
    "k8s.io/cluster-autoscaler/node-template/taint/nvidia.com/gpu"     = "true:NoSchedule"

    # auto discovery tags (so --node-group-auto-discovery finds this group)
    "k8s.io/cluster-autoscaler/enabled"             = "true"
    "k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned"
  }

  depends_on = [aws_iam_role_policy_attachment.node]
}

resource "aws_eks_node_group" "system" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "system"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = aws_subnet.public[*].id
  # only use for NAT
  # subnet_ids = aws_subnet.private[*].id

  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = [var.system_instance_type]
  capacity_type  = "ON_DEMAND"
  disk_size      = 20

  scaling_config {
    desired_size = 1
    min_size     = 1 # at least one node must always run system pods
    max_size     = 2
  }

  labels = { "workload" = "system" }

  depends_on = [aws_iam_role_policy_attachment.node]
}