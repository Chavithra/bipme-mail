terraform {
  required_providers {
    outscale = {
      source  = "outscale/outscale"
      version = "1.6.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

provider "outscale" {
  api {
    region = var.region
  }
}
