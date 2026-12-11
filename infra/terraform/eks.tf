variable "eks_version" {
  description = "Version de Kubernetes (support standard). Verifiee avec describe-cluster-versions."
  type        = string
  default     = "1.35"
}

data "aws_iam_role" "lab_role" {
  name = "LabRole"
}

resource "aws_eks_cluster" "shopops" {
  name     = local.cluster_name
  role_arn = data.aws_iam_role.lab_role.arn
  version  = var.eks_version

  vpc_config {
    subnet_ids              = aws_subnet.public[*].id
    endpoint_public_access  = true
    endpoint_private_access = false
  }
}

# Les pods (EBS CSI, cart) obtiennent les droits de LabRole via l'IMDS :
# il faut autoriser 2 sauts reseau, sinon erreur 401.
resource "aws_launch_template" "workers" {
  name_prefix = "shopops-workers-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
}

resource "aws_eks_node_group" "workers" {
  cluster_name    = aws_eks_cluster.shopops.name
  node_group_name = "shopops-workers"
  node_role_arn   = data.aws_iam_role.lab_role.arn
  subnet_ids      = aws_subnet.public[*].id
  instance_types  = ["t3.medium"]
  ami_type        = "AL2023_x86_64_STANDARD"

  launch_template {
    id      = aws_launch_template.workers.id
    version = aws_launch_template.workers.latest_version
  }

  scaling_config {
    desired_size = 2
    max_size     = 3
    min_size     = 1
  }
}

resource "aws_eks_addon" "ebs_csi" {
  cluster_name = aws_eks_cluster.shopops.name
  addon_name   = "aws-ebs-csi-driver"

  depends_on = [aws_eks_node_group.workers]
}

resource "aws_eks_addon" "metrics_server" {
  cluster_name = aws_eks_cluster.shopops.name
  addon_name   = "metrics-server"

  depends_on = [aws_eks_node_group.workers]
}
