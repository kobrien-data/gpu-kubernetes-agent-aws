# control plane role
data "aws_iam_policy_document" "cluster_assume" {
    statement {
        actions = ["sts:AssumeRole"]
        principals {
            type = "Service"
            identifiers = ["eks.amazonaws.com"]
        }
    }
}

resource "aws_iam_role" "cluster" {
    name = "${var.cluster_name}-cluster"
    assume_role_policy = data.aws_iam_policy_document.cluster_assume.json
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
    role = aws_iam_role.cluster_name
    policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

# worker node role
data "aws_iam_policy_document" "node_assume" {
    statement {
        actions = ["sts:AssumeRole"]
        principals {
            type = "Service"
            identifiers = ["ec2.amazonaws.com"]
        }
    }
}

resource "aws_iam_role" "node" {
    name               = "${var.cluster_name}-node"
    assume_role_policy = data.aws_iam_policy_document.node_assume.json
}

# nodes need these 3 managed policies
resource "aws_iam_role_policy_attachment" "node" {
    for_each = toset([
        "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
        "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
        "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
    ])
    role = aws_iam_role.node.name
    policy_arn = each.value
}