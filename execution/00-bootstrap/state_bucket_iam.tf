# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

/********************************************
 Terraform state bucket access per stage
*********************************************/

locals {
  # Default GCS backend prefixes for each stage service account. Override them
  # with var.tf_state_prefixes so they match the `prefix` in each stage's
  # provider.tf. A stage service account that runs several stages (for example
  # security) needs every one of those prefixes, or one parent prefix that the
  # stage prefixes are nested under (for example "security/cloudsql").
  default_tf_state_prefixes = {
    organization                  = ["organization"]
    networking                    = ["networking"]
    dns_managed_zones             = ["dns_managed_zones"]
    dns_response_policy           = ["dns_response_policy"]
    security                      = ["security"]
    cloudsql_producer             = ["producer/cloudsql"]
    alloydb_producer              = ["producer/alloydb"]
    mrc_producer                  = ["producer/mrc"]
    vertex_producer               = ["producer/vertex"]
    gke_producer                  = ["producer/gke"]
    bigquery_producer             = ["producer/bigquery"]
    producer_connectivity         = ["producer_connectivity"]
    gce_consumer                  = ["consumer/gce"]
    cloudrun_consumer             = ["consumer/cloudrun"]
    mig_consumer                  = ["consumer/mig"]
    workbench_consumer            = ["consumer/workbench"]
    consumer_load_balancing       = ["consumer_load_balancing"]
    consumer_vpc_access_connector = ["consumer/vpc_access_connector"]
    appengine_consumer            = ["consumer/appengine"]
    umig_consumer                 = ["consumer/umig"]
    network_security_integration  = ["network_security_integration"]
  }

  # Service account that runs each stage, keyed like default_tf_state_prefixes.
  stage_service_accounts = {
    organization                  = module.organization.iam_email
    networking                    = module.networking.iam_email
    dns_managed_zones             = module.dns_managed_zones.iam_email
    dns_response_policy           = module.dns_response_policy.iam_email
    security                      = module.security.iam_email
    cloudsql_producer             = module.cloudsql_producer.iam_email
    alloydb_producer              = module.alloydb_producer.iam_email
    mrc_producer                  = module.mrc_producer.iam_email
    vertex_producer               = module.vertex_producer.iam_email
    gke_producer                  = module.gke_producer.iam_email
    bigquery_producer             = module.bigquery_producer.iam_email
    producer_connectivity         = module.producer_connectivity.iam_email
    gce_consumer                  = module.gce_consumer.iam_email
    cloudrun_consumer             = module.cloudrun_consumer.iam_email
    mig_consumer                  = module.mig_consumer.iam_email
    workbench_consumer            = module.workbench_consumer.iam_email
    consumer_load_balancing       = module.consumer_load_balancing.iam_email
    consumer_vpc_access_connector = module.consumer_vpc_access_connector.iam_email
    appengine_consumer            = module.appengine_consumer.iam_email
    umig_consumer                 = module.umig_consumer.iam_email
    network_security_integration  = module.network_security_integration.iam_email
  }

  # Effective prefixes without leading or trailing slashes.
  tf_state_prefixes = {
    for stage, prefixes in merge(local.default_tf_state_prefixes, var.tf_state_prefixes) :
    stage => distinct([for prefix in prefixes : trim(prefix, "/")])
  }

  tf_state_prefix_pairs = flatten([
    for stage, prefixes in local.tf_state_prefixes : [
      for prefix in prefixes : { stage = stage, prefix = prefix }
    ]
  ])

  # Two stages must not share a prefix, or nest one inside the other, because
  # either one could then read or overwrite the other's state.
  tf_state_prefix_conflicts = distinct([
    for pair in setproduct(local.tf_state_prefix_pairs, local.tf_state_prefix_pairs) :
    "${pair[0].stage} (${pair[0].prefix}) and ${pair[1].stage} (${pair[1].prefix})"
    if pair[0].stage != pair[1].stage && startswith("${pair[1].prefix}/", "${pair[0].prefix}/")
  ])

  unknown_tf_state_prefix_keys = setsubtract(keys(var.tf_state_prefixes), keys(local.stage_service_accounts))
}

# Each stage service account can create, read, update and delete objects only
# under its own state prefixes. The bucket-level clause lets it list objects,
# which the Terraform GCS backend does during `terraform init`; listing returns
# object names, not their contents.
resource "google_storage_bucket_iam_member" "tf_state_access" {
  for_each = local.stage_service_accounts
  bucket   = module.google_storage_bucket.name
  role     = "roles/storage.objectAdmin"
  member   = each.value

  condition {
    title       = "tf-state-${replace(each.key, "_", "-")}"
    description = "Terraform state access for the ${each.key} stage only."
    expression = join(" || ", concat(
      ["resource.type == \"storage.googleapis.com/Bucket\""],
      [
        for prefix in local.tf_state_prefixes[each.key] :
        "resource.name.startsWith(\"projects/_/buckets/${module.google_storage_bucket.name}/objects/${prefix}/\")"
      ],
    ))
  }

  lifecycle {
    precondition {
      condition     = length(local.unknown_tf_state_prefix_keys) == 0
      error_message = "Unknown keys in tf_state_prefixes: ${join(", ", sort(local.unknown_tf_state_prefix_keys))}. Valid keys: ${join(", ", sort(keys(local.stage_service_accounts)))}."
    }
    precondition {
      condition     = length(local.tf_state_prefixes[each.key]) > 0 && alltrue([for prefix in local.tf_state_prefixes[each.key] : prefix != ""])
      error_message = "tf_state_prefixes.${each.key} must contain at least one non-empty prefix."
    }
    precondition {
      condition     = length(local.tf_state_prefix_conflicts) == 0
      error_message = "Stages must not share or nest Terraform state prefixes: ${join("; ", local.tf_state_prefix_conflicts)}."
    }
  }
}
