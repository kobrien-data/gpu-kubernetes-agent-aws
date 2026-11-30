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
