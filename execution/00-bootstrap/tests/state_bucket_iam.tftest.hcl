mock_provider "google" {}
mock_provider "google-beta" {}

variables {
  organization_id                      = "123456789"
  bootstrap_project_id                 = "bootstrap-proj"
  folder_id                            = "folders/123"
  network_hostproject_id               = "host-proj"
  network_serviceproject_id            = "svc-proj"
  gcs_bucket_name                      = "tf-state-bucket"
  gcs_bucket_location                  = "US"
  consumer_appengine_administrator     = ["user:admin@example.com"]
  consumer_cloudrun_administrator      = ["user:admin@example.com"]
  consumer_gce_administrator           = ["user:admin@example.com"]
  consumer_lb_administrator            = ["user:admin@example.com"]
  consumer_mig_administrator           = ["user:admin@example.com"]
  consumer_umig_administrator          = ["user:admin@example.com"]
  consumer_vpc_connector_administrator = ["user:admin@example.com"]
  consumer_workbench_administrator     = ["user:admin@example.com"]
  dns_managed_zones_administrator      = ["user:admin@example.com"]
  dns_response_policy_administrator    = ["user:admin@example.com"]
  networking_administrator             = ["user:admin@example.com"]
  nsi_administrator                    = ["user:admin@example.com"]
  organization_administrator           = ["user:admin@example.com"]
  producer_alloydb_administrator       = ["user:admin@example.com"]
  producer_bigquery_administrator      = ["user:admin@example.com"]
  producer_cloudsql_administrator      = ["user:admin@example.com"]
  producer_connectivity_administrator  = ["user:admin@example.com"]
  producer_gke_administrator           = ["user:admin@example.com"]
  producer_mrc_administrator           = ["user:admin@example.com"]
  producer_vertex_administrator        = ["user:admin@example.com"]
  security_administrator               = ["user:admin@example.com"]
}

run "default_prefixes" {
  command = plan

  assert {
    condition     = length(google_storage_bucket_iam_member.tf_state_access) == 21
    error_message = "Expected one state grant per stage service account."
  }
  assert {
    condition     = google_storage_bucket_iam_member.tf_state_access["security"].condition[0].expression == "resource.type == \"storage.googleapis.com/Bucket\" || resource.name.startsWith(\"projects/_/buckets/tf-state-bucket/objects/security/\")"
    error_message = "Unexpected condition: ${google_storage_bucket_iam_member.tf_state_access["security"].condition[0].expression}"
  }
  assert {
    condition     = google_storage_bucket_iam_member.tf_state_access["gke_producer"].role == "roles/storage.objectAdmin"
    error_message = "Unexpected role."
  }
  assert {
    condition     = module.google_storage_bucket.bucket.uniform_bucket_level_access == true && module.google_storage_bucket.bucket.public_access_prevention == "enforced"
    error_message = "State bucket must enforce UBLA and public access prevention."
  }
}

run "override_prefixes" {
  command = plan

  variables {
    tf_state_prefixes = {
      security = ["security_cloudsql_stage", "/security_gce_stage/"]
    }
  }

  assert {
    condition     = google_storage_bucket_iam_member.tf_state_access["security"].condition[0].expression == "resource.type == \"storage.googleapis.com/Bucket\" || resource.name.startsWith(\"projects/_/buckets/tf-state-bucket/objects/security_cloudsql_stage/\") || resource.name.startsWith(\"projects/_/buckets/tf-state-bucket/objects/security_gce_stage/\")"
    error_message = "Unexpected condition: ${google_storage_bucket_iam_member.tf_state_access["security"].condition[0].expression}"
  }
  assert {
    condition     = google_storage_bucket_iam_member.tf_state_access["networking"].condition[0].expression == "resource.type == \"storage.googleapis.com/Bucket\" || resource.name.startsWith(\"projects/_/buckets/tf-state-bucket/objects/networking/\")"
    error_message = "Defaults must still apply to keys that are not overridden."
  }
}

run "nested_prefixes_rejected" {
  command = plan

  variables {
    tf_state_prefixes = {
      gke_producer = ["producer"]
    }
  }

  expect_failures = [google_storage_bucket_iam_member.tf_state_access]
}

run "unknown_key_rejected" {
  command = plan

  variables {
    tf_state_prefixes = {
      gke = ["producer/gke"]
    }
  }

  expect_failures = [google_storage_bucket_iam_member.tf_state_access]
}

run "empty_prefix_rejected" {
  command = plan

  variables {
    tf_state_prefixes = {
      organization = ["/"]
    }
  }

  expect_failures = [google_storage_bucket_iam_member.tf_state_access]
}

run "gke_producer_roles" {
  command = plan

  assert {
    condition     = google_project_iam_member.gke_producer_node_service_account_roles.role == "roles/resourcemanager.projectIamAdmin" && google_project_iam_member.gke_producer_node_service_account_roles.project == "svc-proj"
    error_message = "Unexpected GKE producer IAM admin binding."
  }
  assert {
    condition     = google_project_iam_member.gke_producer_node_service_account_roles.condition[0].expression == "api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([\"roles/container.defaultNodeServiceAccount\",\"roles/monitoring.metricWriter\",\"roles/stackdriver.resourceMetadata.writer\"])"
    error_message = "Unexpected condition: ${google_project_iam_member.gke_producer_node_service_account_roles.condition[0].expression}"
  }
}
