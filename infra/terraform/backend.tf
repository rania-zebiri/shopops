terraform {
  backend "s3" {
    bucket         = "shopops-tfstate-265172962710"
    key            = "shopops/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "shopops-tf-lock"
    encrypt        = true
  }
}
