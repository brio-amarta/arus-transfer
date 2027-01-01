variable "project_id" {
  description = "Existing sandbox project with billing and Service Usage API enabled"
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "Expected a Google Cloud project ID (6 to 30 characters)."
  }
}

variable "region" {
  type    = string
  default = "asia-southeast2"
}

provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  name = "brio-banking"
  services = toset([
    "compute.googleapis.com",
    "container.googleapis.com",
    "artifactregistry.googleapis.com",
    "iam.googleapis.com",
    "cloudresourcemanager.googleapis.com"
  ])
}

resource "google_project_service" "api" {
  for_each           = local.services
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_compute_network" "banking" {
  name                    = local.name
  auto_create_subnetworks = false
  depends_on              = [google_project_service.api]
}

resource "google_compute_subnetwork" "gke" {
  name                     = local.name
  network                  = google_compute_network.banking.id
  region                   = var.region
  ip_cidr_range            = "10.40.0.0/20"
  private_ip_google_access = true
  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.44.0.0/16"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.45.0.0/20"
  }
}

resource "google_artifact_registry_repository" "images" {
  repository_id = local.name
  location      = var.region
  format        = "DOCKER"
  depends_on    = [google_project_service.api]
}

resource "google_service_account" "nodes" {
  account_id   = "brio-banking-nodes"
  display_name = "Banking demo GKE nodes"
  depends_on   = [google_project_service.api]
}

resource "google_project_iam_member" "node_permissions" {
  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount"
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_artifact_registry_repository_iam_member" "pull" {
  location   = var.region
  repository = google_artifact_registry_repository.images.repository_id
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_container_cluster" "banking" {
  name                = local.name
  location            = var.region
  enable_autopilot    = true
  deletion_protection = false # Disposable portfolio environment only.
  network             = google_compute_network.banking.id
  subnetwork          = google_compute_subnetwork.gke.id

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  cluster_autoscaling {
    auto_provisioning_defaults {
      service_account = google_service_account.nodes.email
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }
  release_channel {
    channel = "REGULAR"
  }
  depends_on = [
    google_project_iam_member.node_permissions,
    google_artifact_registry_repository_iam_member.pull
  ]
}

output "registry" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
}
output "cluster" {
  value = google_container_cluster.banking.name
}
output "project_id" {
  value = var.project_id
}
output "region" {
  value = var.region
}
