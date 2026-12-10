terraform {
  required_version = ">= 1.5"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.12"
    }
  }

  backend "remote" {
    hostname     = "tf.pulumi.com"
    organization = "luiz1361-gmail-com"

    workspaces {
      name = "terraform-github_prod"
    }
  }
}
