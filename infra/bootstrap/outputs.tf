output "state_bucket_name" {
  description = "Name of the S3 bucket holding Terraform remote state. Use this in the backend \"s3\" block of other stacks."
  value       = aws_s3_bucket.state.id
}

output "state_bucket_arn" {
  description = "ARN of the state bucket (useful for IAM policies)."
  value       = aws_s3_bucket.state.arn
}

output "region" {
  description = "Region the state bucket lives in; must match the backend's region."
  value       = var.region
}
