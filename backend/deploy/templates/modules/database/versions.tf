terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Genera la contrasena del usuario maestro de la base de datos (D-42).
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
