output "gke_node_sa_email" {
  description = "GKE node service account email"
  value       = google_service_account.gke_nodes.email
}

output "gitlab_ci_sa_email" {
  description = "GitLab CI service account email"
  value       = google_service_account.gitlab_ci.email
}
