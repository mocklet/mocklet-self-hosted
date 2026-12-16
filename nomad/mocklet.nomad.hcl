# Mocklet on Nomad: one `mocklet-server --role=all` task per allocation, a
# prestart task that applies database migrations, secrets from Nomad Variables
# and a service registered in Nomad service discovery.
#
# Guide: docs/nomad.md. Run with:
#   nomad job run -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl

variable "job_name" {
  type        = string
  default     = "mocklet"
  description = "Job name. Secrets are read from the Nomad Variable nomad/jobs/<job_name>."
}

variable "namespace" {
  type    = string
  default = "default"
}

variable "datacenters" {
  type    = list(string)
  default = ["*"]
}

variable "image" {
  type = string
  # TODO(release): replace with the published image name.
  default = "mocklet/mocklet-server:latest"
}

variable "domain" {
  type        = string
  description = "Public hostname of the web UI and API, for example mocklet.example.com."
  validation {
    condition     = var.domain != "" && regex_replace(var.domain, "^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", "") == ""
    error_message = "Set domain to a lowercase DNS name, for example mocklet.example.com."
  }
}

variable "mock_domain" {
  type        = string
  default     = ""
  description = "Base domain for mock hosts (<label>.<mock_domain>). Defaults to domain."
}

variable "public_url" {
  type        = string
  default     = ""
  description = "Public origin used in links and OAuth redirects. Defaults to https://<domain>."
}

variable "trusted_proxies" {
  type        = string
  description = "Comma-separated CIDRs of the reverse proxy as seen by Mocklet (MOCKLET_TRUSTED_PROXIES)."
  validation {
    condition     = length([for cidr in split(",", var.trusted_proxies) : cidr if !can(cidrhost(trimspace(cidr), 0))]) == 0
    error_message = "Set trusted_proxies to one or more comma-separated CIDRs, for example 10.0.0.5/32."
  }
}

variable "count" {
  type        = number
  default     = 1
  description = "Number of allocations. More than one needs redis_addr and S3 HAR storage."
}

variable "mysql_address" {
  type        = string
  default     = ""
  description = "MySQL host:port. When empty, the first instance of the Nomad service mysql_service is used."
}

variable "mysql_service" {
  type    = string
  default = "mocklet-mysql"
}

variable "mysql_database" {
  type    = string
  default = "mocklet"
}

variable "mysql_user" {
  type    = string
  default = "mocklet"
}

variable "mysql_params" {
  type        = string
  default     = "parseTime=true"
  description = "DSN parameters, for example parseTime=true&tls=true."
}

variable "redis_addr" {
  type        = string
  default     = ""
  description = "Redis host:port. Required when count > 1; empty runs without Redis."
}

variable "har_storage" {
  type        = string
  default     = "local"
  description = "local (host volume at /data) or s3 (S3_* items in the Nomad Variable)."
  validation {
    condition     = contains(["local", "s3"], var.har_storage)
    error_message = "Set har_storage to local or s3."
  }
}

variable "data_volume" {
  type        = string
  default     = "mocklet-data"
  description = "Name of the host volume mounted at /data when har_storage is local."
}

variable "service_name" {
  type    = string
  default = "mocklet"
}

variable "service_provider" {
  type    = string
  default = "nomad"
  validation {
    condition     = contains(["nomad", "consul"], var.service_provider)
    error_message = "Set service_provider to nomad or consul."
  }
}

variable "http_port" {
  type        = number
  default     = 0
  description = "Static host port. 0 lets Nomad pick a dynamic port (use service discovery in the proxy)."
}

variable "traefik" {
  type        = bool
  default     = true
  description = "Add Traefik routing tags to the service."
}

variable "traefik_entrypoint" {
  type    = string
  default = "websecure"
}

variable "traefik_certresolver" {
  type        = string
  default     = "letsencrypt"
  description = "Traefik certificate resolver with a DNS-01 challenge (needed for the wildcard). Empty disables the resolver tags."
}

variable "extra_tags" {
  type    = list(string)
  default = []
}

variable "env" {
  type        = map(string)
  default     = {}
  description = "Non-secret settings passed as environment variables, for example EMAIL_PROVIDER or SIGNUP_ENABLED."
}

variable "cpu" {
  type    = number
  default = 500
}

variable "memory" {
  type    = number
  default = 512
}

variable "memory_max" {
  type        = number
  default     = 0
  description = "Memory ceiling in MB when the cluster enables memory oversubscription; 0 disables it."
}

locals {
  mock_domain = var.mock_domain != "" ? var.mock_domain : var.domain
  public_url  = var.public_url != "" ? var.public_url : "https://${var.domain}"
  secrets_var = "nomad/jobs/${var.job_name}"
  # Guard: Nomad has no cross-variable validation, so fail here when several
  # allocations would run without shared state. The error names the problem.
  scale_ok = var.count <= 1 || (var.redis_addr != "" && var.har_storage == "s3")
  count    = local.scale_ok ? var.count : file("ERROR: count > 1 needs redis_addr and har_storage = \"s3\"")

  mock_host_regexp = "^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.${replace(local.mock_domain, ".", "\\.")}$"
  traefik_router   = var.service_name
  traefik_tags = var.traefik ? concat([
    "traefik.enable=true",
    "traefik.http.routers.${local.traefik_router}.rule=Host(`${var.domain}`) || Host(`api.${var.domain}`) || Host(`app.${var.domain}`) || HostRegexp(`${local.mock_host_regexp}`)",
    "traefik.http.routers.${local.traefik_router}.entrypoints=${var.traefik_entrypoint}",
    "traefik.http.routers.${local.traefik_router}.tls=true",
    ], var.traefik_certresolver == "" ? [] : [
    "traefik.http.routers.${local.traefik_router}.tls.certresolver=${var.traefik_certresolver}",
    "traefik.http.routers.${local.traefik_router}.tls.domains[0].main=${var.domain}",
    "traefik.http.routers.${local.traefik_router}.tls.domains[0].sans=${join(",", distinct(["*.${var.domain}", "*.${local.mock_domain}"]))}",
  ]) : []

  # Settings shared by the migrate and server tasks. Secrets come from the
  # template below and never appear in the job specification.
  common_env = merge(var.env, {
    MODE                    = "Prod"
    MOCKLET_DISTRIBUTION    = "nomad"
    MOCKLET_DOMAIN          = var.domain
    MOCKLET_MOCK_DOMAIN     = local.mock_domain
    APP_PUBLIC_URL          = local.public_url
    MOCKLET_TRUSTED_PROXIES = var.trusted_proxies
    MOCKLET_HTTP_ADDR       = ":8080"
    MOCKLET_DATA_DIR        = "/data"
    MOCKLET_REDIS           = var.redis_addr == "" ? "off" : "on"
    REDIS_ADDR              = var.redis_addr
    HAR_STORAGE             = var.har_storage == "s3" ? "s3" : "filesystem"
  })

  mysql_lookup           = var.service_provider == "consul" ? "service" : "nomadService"
  mysql_address_template = var.mysql_address != "" ? var.mysql_address : "{{ range $i, $s := ${local.mysql_lookup} \"${var.mysql_service}\" }}{{ if eq $i 0 }}{{ $s.Address }}:{{ $s.Port }}{{ end }}{{ end }}"

  # Rendered into secrets/mocklet.env (env = true). Required items: jwt_secret,
  # secret_key, mysql_password. Every other item whose name is an upper-case
  # environment variable (for example SMTP_PASSWORD or S3_SECRET_ACCESS_KEY) is
  # exported as is. Values must not contain line breaks.
  secrets_template = <<-EOT
    {{- with nomadVar "${local.secrets_var}" }}
    JWT_SECRET={{ .jwt_secret }}
    MOCKLET_SECRET_KEY={{ .secret_key }}
    MYSQL_DSN=${var.mysql_user}:{{ .mysql_password }}@tcp(${local.mysql_address_template})/${var.mysql_database}?${var.mysql_params}
    {{- range $k, $v := . }}{{ if and (eq $k ($k | toUpper)) (ne $k ($k | toLower)) }}
    {{ $k }}={{ $v }}
    {{- end }}{{ end }}
    {{- end }}
  EOT
}

job "mocklet" {
  name        = var.job_name
  namespace   = var.namespace
  datacenters = var.datacenters
  type        = "service"

  meta {
    distribution = "nomad"
  }

  update {
    max_parallel      = 1
    health_check      = "checks"
    min_healthy_time  = "10s"
    healthy_deadline  = "10m"
    progress_deadline = "20m"
    auto_revert       = true
  }

  group "mocklet" {
    count = local.count

    network {
      # Dynamic port by default; a static one when http_port is set.
      dynamic "port" {
        for_each = var.http_port > 0 ? [] : ["http"]
        labels   = [port.value]
        content {
          to = 8080
        }
      }
      dynamic "port" {
        for_each = var.http_port > 0 ? ["http"] : []
        labels   = [port.value]
        content {
          static = var.http_port
          to     = 8080
        }
      }
    }

    dynamic "volume" {
      for_each = var.har_storage == "local" ? [var.data_volume] : []
      labels   = ["data"]
      content {
        type      = "host"
        source    = volume.value
        read_only = false
      }
    }

    # Lets the proxy stop routing to the allocation before the server stops.
    shutdown_delay = "5s"

    restart {
      attempts = 3
      interval = "10m"
      delay    = "15s"
      mode     = "delay"
    }

    service {
      name     = var.service_name
      port     = "http"
      provider = var.service_provider
      tags     = concat(local.traefik_tags, var.extra_tags)

      check {
        name     = "health"
        type     = "http"
        path     = "/health"
        interval = "15s"
        timeout  = "5s"

        check_restart {
          # Restart only after a long outage: /health also checks MySQL and Redis.
          limit = 8
          grace = "2m"
        }
      }
    }

    task "migrate" {
      driver = "docker"

      lifecycle {
        hook    = "prestart"
        sidecar = false
      }

      config {
        image = var.image
        args  = ["migrate"]
      }

      env = merge(local.common_env, {
        MOCKLET_MIGRATE_DB_WAIT   = "3m"
        MOCKLET_MIGRATE_LOCK_WAIT = "10m"
      })

      template {
        data        = local.secrets_template
        destination = "secrets/mocklet.env"
        env         = true
        # A restart picks up a MySQL address that appeared after the first render.
        change_mode = "restart"
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }

    task "server" {
      driver = "docker"

      config {
        image = var.image
        args  = ["serve", "--role=all"]
        ports = ["http"]
      }

      env = merge(local.common_env, {
        # The migrate task has already applied migrations.
        MOCKLET_AUTO_MIGRATE    = "false"
        MOCKLET_LEADER_ELECTION = "true"
      })

      dynamic "volume_mount" {
        for_each = var.har_storage == "local" ? ["data"] : []
        content {
          volume      = volume_mount.value
          destination = "/data"
          read_only   = false
        }
      }

      template {
        data        = local.secrets_template
        destination = "secrets/mocklet.env"
        env         = true
        change_mode = "restart"
      }

      kill_timeout = "30s"

      resources {
        cpu        = var.cpu
        memory     = var.memory
        memory_max = var.memory_max
      }
    }
  }
}
