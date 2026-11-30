data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # EKS needs this

  tags = { Name = "${var.cluster_name}-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
}

# 2 public subnets, one per AZ
resource "aws_subnet" "public" {
  count                   = var.az_count
  vpc_id                  = aws_vpc.main.id
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  map_public_ip_on_launch = true

  tags = {
    "Name"                                      = "${var.cluster_name}-public-${count.index}"
    "kubernetes.io/role/elb"                    = "1"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

# 2 private subnets, one per AZ. Larger (/20) for pod IPs (add this if using NAT)
# resource "aws_subnet" "private" {
#     count = var.az_count
#     vpc_id     = aws_vpc.main.id
#     availability_zone = data.aws_availability_zones.available.names[count.index]
#     cidr_block = cidrsubnet(var.vpc_cidr, 4, count.index + 1)
#     map_public_ip_on_launch = true
#   
#     tags = {
#     "Name"                                      = "${var.cluster_name}-private-${count.index}"
#     "kubernetes.io/role/elb"                    = "1"
#     "kubernetes.io/cluster/${var.cluster_name}" = "shared"
#     }
# }

# resource "aws_eip" "nat" {
#     domain = "vpc"
# }
# 
# resource "aws_nat_gateway" "nat" {
#     allocation_id = aws_eip.nat.id
#     subnet_id = aws_subnet.public[0].id # NAT lives in a public subnet
#     depends_on = [aws_internet_gateway.igw]
# }

# Public route table --> IGW
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}

resource "aws_route_table_association" "public" {
  count          = var.az_count
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Private route table --> NAT (add this if using NAT)
# resource "aws_route_table" "private" {
#     vpc_id = aws_vpc.main.id
#     route {
#         cidr_block = "0.0.0.0/0"
#         gateway_id = aws_nat_gateway.nat.id
#     }
# }
# 
# resource "aws_route_table_association" "private" {
#     count = var.az_count
#     subnet_id = aws_subnet.private[count.index].id
#     route_table_id = aws_route_table.private.id
# }