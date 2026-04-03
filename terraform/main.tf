module "vpc" {
  source = "./modules/vpc"

  project_id    = var.project_id
  region        = var.region
  environment   = var.environment
  vpc_name      = var.vpc_name
  subnet_cidr   = var.subnet_cidr
  pods_cidr     = var.pods_cidr
  services_cidr = var.services_cidr
}

module "gke" {
  source = "./modules/gke"

  project_id          = var.project_id
  region              = var.region
  environment         = var.environment
  cluster_name        = var.cluster_name
  network_id          = module.vpc.network_id
  subnet_id           = module.vpc.subnet_id
  pods_range_name     = module.vpc.pods_range_name
  services_range_name = module.vpc.services_range_name
  node_machine_type   = var.node_machine_type
  min_node_count      = var.min_node_count
  max_node_count      = var.max_node_count
  initial_node_count  = var.initial_node_count
  node_sa_email       = module.iam.gke_node_sa_email
}

module "artifact_registry" {
  source = "./modules/artifact-registry"

  project_id  = var.project_id
  region      = var.region
  environment = var.environment
}

module "iam" {
  source = "./modules/iam"

  project_id  = var.project_id
  environment = var.environment
}
