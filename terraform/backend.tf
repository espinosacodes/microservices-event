terraform {
  backend "gcs" {
    # Bucket name is set via -backend-config in CI/CD
    # e.g. terraform init -backend-config="bucket=my-tf-state-bucket"
    prefix = "terraform/state"
  }
}
