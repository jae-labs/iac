terraform {
  required_version = ">= 1.5"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 9.3"
    }
  }

  backend "remote" {
    hostname     = "tf.pulumi.com"
    organization = "luiz1361-gmail-com"

    workspaces {
      name = "terraform-oci_prod"
    }
  }
}
