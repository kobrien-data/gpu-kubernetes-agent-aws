data "aws_caller_identity" "current" {}

locals {
  # Globally unique bucket name. Adding the account suffix ensure it doesn't clash with another bucket.
  state_bucket_name = coalesce(
    var.state_bucket_name,
    "${var.project}-tfstate-${data.aws_caller_identity.current.account_id}"
  )

  tags = merge(
    {
      Project   = var.project
      ManagedBy = "terraform"
      Stack     = "bootstrap"
    },
    var.tags,
  )
}

# ---------------------------------------------------------------------------
# Remote state bucket
# ---------------------------------------------------------------------------
# The bucket resource itself only declares the name because inline arguments are deprecated in AWS provider v4+
resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket_name

  # Guards against accidental deletion of the bucket that holds all of the state information.
  lifecycle {
    prevent_destroy = true
  }
}

# Keeps old versions of the state file so state can be recovered if something is applied incorrectly
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt state at rest. SSE-S3 (AES256) needs no key management
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# State can contain secrets so it's important to ensure it can't be accessed/read publicly
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Bucket ownership is enforced meaning ACL (Access Control Lists) can't be applied here
# Explicitly defining this narrows down who exactly owns the bucket
resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}
