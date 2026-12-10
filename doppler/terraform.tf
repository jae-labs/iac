terraform {
  required_version = ">= 1.5"

  required_providers {
    doppler = {
      source  = "DopplerHQ/doppler"
      version = "~> 1.13"
    }
  }

  backend "remote" {
    hostname     = "tf.pulumi.com"
    organization = "luiz1361-gmail-com"

    workspaces {
      name = "terraform-doppler_prod"
    }
  }
}
