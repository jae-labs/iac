terraform {
  required_version = ">= 1.5"

  required_providers {
    tailscale = {
      source  = "tailscale/tailscale"
      version = "~> 0.29"
    }
  }

  backend "remote" {
    hostname     = "tf.pulumi.com"
    organization = "luiz1361-gmail-com"

    workspaces {
      name = "terraform-tailscale_prod"
    }
  }
}
