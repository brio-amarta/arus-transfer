# No ADC, no API calls, no cloud resources.
mock_provider "google" {}

variables {
  project_id = "brio-demo-test"
}

run "sandbox_plan" {
  command = plan

  assert {
    condition     = google_container_cluster.banking.enable_autopilot && google_container_cluster.banking.location == "asia-southeast2"
    error_message = "Expected regional Autopilot in Jakarta."
  }
  assert {
    condition     = !google_compute_network.banking.auto_create_subnetworks && length(google_compute_subnetwork.gke.secondary_ip_range) == 2
    error_message = "The VPC must have explicit secondary ranges."
  }
  assert {
    condition     = google_artifact_registry_repository_iam_member.pull.role == "roles/artifactregistry.reader" && output.registry == "asia-southeast2-docker.pkg.dev/brio-demo-test/brio-banking"
    error_message = "Unexpected image permissions or registry address."
  }
}

run "reject_bad_project" {
  command = plan
  variables {
    project_id = "not a project id"
  }
  expect_failures = [var.project_id]
}
