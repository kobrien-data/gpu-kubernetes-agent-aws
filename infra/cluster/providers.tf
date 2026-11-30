provider "aws" {
    region = var.region

    default_tags {
        tags = local.tags
    }
}

# no config needed, used for the OIDC thumbprint
provider "tls" {}

