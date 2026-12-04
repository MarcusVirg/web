data "cloudflare_zone" "primary" {
  count = var.custom_domains_enabled ? 1 : 0

  filter = {
    account = {
      id = var.cloudflare_account_id
    }
    name = var.domain
  }
}

resource "cloudflare_worker" "personal_web" {
  account_id = var.cloudflare_account_id
  name       = var.worker_name
  tags       = ["managed-by:terraform", "project:personal-web"]

  subdomain = {
    enabled          = false
    previews_enabled = true
  }

  observability = {
    enabled            = true
    head_sampling_rate = 1
    logs = {
      enabled            = true
      head_sampling_rate = 1
      invocation_logs    = true
      persist            = true
    }
  }
}

resource "cloudflare_d1_database" "comments" {
  account_id            = var.cloudflare_account_id
  name                  = "personal-web"
  primary_location_hint = "enam"
  read_replication = {
    mode = "disabled"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "cloudflare_workers_custom_domain" "personal_web" {
  for_each = var.custom_domains_enabled ? toset([var.domain, "www.${var.domain}"]) : toset([])

  account_id = var.cloudflare_account_id
  hostname   = each.value
  service    = cloudflare_worker.personal_web.name
  zone_id    = data.cloudflare_zone.primary[0].id
}
