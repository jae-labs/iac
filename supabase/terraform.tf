terraform {
  required_version = ">= 1.5"

  required_providers {
    supabase = {
      source  = "supabase/supabase"
      version = "~> 1.12.0"
    }
  }

  backend "remote" {
    hostname     = "tf.pulumi.com"
    organization = "luiz1361-gmail-com"

    workspaces {
      name = "terraform-supabase_prod"
    }
  }
}
