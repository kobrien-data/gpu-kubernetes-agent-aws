resource "aws_eks_node_group" "gpu" {
    cluster_name = aws_eks_cluster.main.name
    node_group_name = "gpu"
    node_role_arn = aws_iam_role.node.arn
    subnet_ids = aws_subnet.public[*].id
    # only use for NAT
    # subnet_ids = aws_subnet.private[*].id

    ami_type = "AL2023_x86_64_NVIDIA"
    instance_types = [var.gpu_instance_type]
    capacity_type = "ON_DEMAND"
    disk_size = 100

    scaling_config {
        desired_size = 1
        min_size = 0 # scales to 0 when idle
        max_size = 3
    }

    # keep non-GPU pods off GPU nodes
    taint {
        key = "nvidia.com/gpu"
        value = "true"
        effect = "NO_SCHEDULE"
    }

    labels = { "workload" = "gpu" }

    depends_on = [aws_iam_role_policy_attachment.node]
}