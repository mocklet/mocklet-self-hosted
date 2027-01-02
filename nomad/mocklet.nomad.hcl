# Mocklet on Nomad: one `mocklet-server --role=all` task per allocation, a
# prestart task that applies database migrations, secrets from Nomad Variables
# and a service registered in Nomad service discovery.
#
# Guide: docs/nomad.md. Run with:
#   nomad job run -var-file=mocklet.vars.hcl nomad/mocklet.nomad.hcl
#
# Secrets are read from the Nomad Variable nomad/jobs/mocklet, which only this
# job can read. To run a second installation in the same namespace, copy this
# file and change both the job label and that path.

variable "namespace" {
  type    = string
  default = "default"
}

variable "datacenters" {
  type    = list(string)
  default = ["*"]
}

variable "image" {
  type    = string
  default = "mocklet/mocklet:1.11.0"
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
  description = "DSN parameters, for example parseTime=true&tls=true. Keep parseTime=true. Add &interpolateParams=false to go back to prepared statements on the server."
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

variable "metrics" {
  type        = bool
  default     = false
  description = "Serve Prometheus metrics on a separate port, registered as the service <service_name>-metrics."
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

# Remote MCP server for AI clients (docs/mcp.md). Off by default.

variable "mcp_enabled" {
  type        = bool
  default     = false
  description = "Run the remote MCP server (group mcp) and turn on Mocklet's OAuth server. Needs a server release with OAuth."
}

variable "mcp_image" {
  type    = string
  default = "mocklet/mcp:1.25.0"
}

variable "mcp_count" {
  type        = number
  default     = 1
  description = "MCP allocations. More than one needs redis_addr and mcp_upload_storage = \"s3\"."
}

variable "mcp_public_url" {
  type        = string
  default     = ""
  description = "Public MCP URL (the OAuth resource). Defaults to https://<domain>/mcp."
}

variable "oauth_issuer" {
  type        = string
  default     = ""
  description = "Public OAuth issuer. Defaults to https://<domain>."
}

variable "mcp_api_url" {
  type        = string
  default     = ""
  description = "Mocklet API URL for the MCP server. Defaults to the first registered address of the Mocklet service; the MCP server sends Host: <domain>."
}

variable "mcp_upload_storage" {
  type        = string
  default     = "filesystem"
  description = "filesystem (allocation directory, one allocation) or s3 (S3_* items in the Nomad Variable)."
  validation {
    condition     = contains(["filesystem", "s3"], var.mcp_upload_storage)
    error_message = "Set mcp_upload_storage to filesystem or s3."
  }
}

variable "mcp_s3_bucket" {
  type        = string
  default     = ""
  description = "Bucket for MCP uploads when mcp_upload_storage is s3. Defaults to the S3_BUCKET item."
}

variable "mcp_env" {
  type        = map(string)
  default     = {}
  description = "Non-secret settings of the MCP server, for example MCP_MAX_HAR_BYTES or MCP_ALLOWED_ORIGINS."
}

variable "mcp_cpu" {
  type    = number
  default = 200
}

variable "mcp_memory" {
  type    = number
  default = 256
}

locals {
  mock_domain = var.mock_domain != "" ? var.mock_domain : var.domain
  public_url  = var.public_url != "" ? var.public_url : "https://${var.domain}"
  secrets_var = "nomad/jobs/mocklet"
  # Guard: Nomad has no cross-variable validation, so fail here when several
  # allocations would run without shared state. The error names the problem.
  scale_ok = var.count <= 1 || (var.redis_addr != "" && var.har_storage == "s3")
  count    = local.scale_ok ? var.count : file("ERROR: count > 1 needs redis_addr and har_storage = \"s3\"")

  mcp_scale_ok = !var.mcp_enabled || var.mcp_count <= 1 || (var.redis_addr != "" && var.mcp_upload_storage == "s3")
  mcp_count    = local.mcp_scale_ok ? var.mcp_count : file("ERROR: mcp_count > 1 needs redis_addr and mcp_upload_storage = \"s3\"")
  mcp_groups   = var.mcp_enabled ? ["mcp"] : []

  oauth_issuer     = var.oauth_issuer != "" ? var.oauth_issuer : "https://${var.domain}"
  mcp_public_url   = var.mcp_public_url != "" ? var.mcp_public_url : "https://${var.domain}/mcp"
  internal_service = "${var.service_name}-internal"
  # OAuth server and token-exchange listener (:8090, a Nomad port without
  # proxy tags) of the server task, only with mcp_enabled.
  oauth_env = var.mcp_enabled ? {
    MOCKLET_OAUTH         = "on"
    MOCKLET_INTERNAL_ADDR = ":8090"
    OAUTH_ISSUER          = local.oauth_issuer
    MCP_RESOURCE_URL      = local.mcp_public_url
    OAUTH_CONSENT_URL     = "${trimsuffix(local.public_url, "/")}/oauth/consent"
  } : {}
  # Appended to the MYSQL_DSN line, so the template is unchanged without MCP.
  oauth_secret_line = var.mcp_enabled ? "\n{{ with .mcp_internal_token }}MOCKLET_MCP_INTERNAL_TOKEN={{ . | toJSON }}{{ end }}" : ""

  mcp_router = "${var.service_name}-mcp"
  mcp_rule   = "Host(`${var.domain}`) && (Path(`/mcp`) || PathPrefix(`/mcp/`) || PathPrefix(`/uploads/`) || PathPrefix(`/downloads/`) || Path(`/.well-known/oauth-protected-resource`) || PathPrefix(`/.well-known/oauth-protected-resource/`))"
  # The certificate of the main router covers <domain>; this router only adds paths.
  mcp_traefik_tags = var.traefik ? [
    "traefik.enable=true",
    "traefik.http.routers.${local.mcp_router}.rule=${local.mcp_rule}",
    "traefik.http.routers.${local.mcp_router}.priority=10000",
    "traefik.http.routers.${local.mcp_router}.entrypoints=${var.traefik_entrypoint}",
    "traefik.http.routers.${local.mcp_router}.tls=true",
  ] : []

  # Secrets of the MCP task: the shared token, the upload signing key and every
  # S3_*, MCP_* or REDIS_* item. MOCKLET_AUTH_INTERNAL_URL and OAUTH_JWKS_URL
  # point at the first registered internal port (token exchange and JWKS), and
  # MOCKLET_API_URL at the first registered Mocklet address unless mcp_api_url
  # is set.
  internal_lookup = var.service_provider == "consul" ? "service" : "nomadService"
  mcp_template    = <<-EOT
    {{- with nomadVar "${local.secrets_var}" }}
    {{- with .mcp_internal_token }}
    MOCKLET_MCP_INTERNAL_TOKEN={{ . | toJSON }}
    {{- end }}
    {{- with .mcp_upload_hmac_key }}
    MCP_UPLOAD_HMAC_KEY={{ . | toJSON }}
    {{- end }}
    {{- range $k, $v := . }}{{ if regexMatch "^(S3|MCP|REDIS)_[A-Z0-9_]*$" $k }}
    {{ $k }}={{ $v | toJSON }}
    {{- end }}{{ end }}
    {{- end }}
    ${var.mcp_s3_bucket != "" ? "S3_BUCKET=${jsonencode(var.mcp_s3_bucket)}" : ""}
    {{- $internal := "${local.internal_service}-service-not-found:8090" }}
    {{- with ${local.internal_lookup} ${jsonencode(local.internal_service)} }}{{ with index . 0 }}{{ $internal = printf "%s:%d" .Address .Port }}{{ end }}{{ end }}
    MOCKLET_AUTH_INTERNAL_URL=http://{{ $internal }}
    OAUTH_JWKS_URL=http://{{ $internal }}/.well-known/jwks.json
    ${var.mcp_api_url != "" ? "MOCKLET_API_URL=${jsonencode(var.mcp_api_url)}" : local.mcp_api_lookup}
  EOT
  mcp_api_lookup  = <<-EOT
    {{- $api := "${var.service_name}-service-not-found:8080" }}
    {{- with ${local.internal_lookup} ${jsonencode(var.service_name)} }}{{ with index . 0 }}{{ $api = printf "%s:%d" .Address .Port }}{{ end }}{{ end }}
    MOCKLET_API_URL=http://{{ $api }}
  EOT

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
  }, var.metrics ? { MOCKLET_METRICS_ADDR = ":9090" } : {})

  # Sets $mysql to host:port. A missing service renders a host name that says
  # so in the server's connection error instead of silently using 127.0.0.1.
  mysql_lookup = var.service_provider == "consul" ? "service" : "nomadService"
  mysql_address_template = var.mysql_address != "" ? "{{- $mysql := ${jsonencode(var.mysql_address)} }}" : join("\n", [
    "{{- $mysql := \"mysql-service-${var.mysql_service}-not-found:3306\" }}",
    "{{- with ${local.mysql_lookup} ${jsonencode(var.mysql_service)} }}{{ with index . 0 }}{{ $mysql = printf \"%s:%d\" .Address .Port }}{{ end }}{{ end }}",
  ])

  # Rendered into secrets/mocklet.env (env = true). Required items: jwt_secret,
  # secret_key, mysql_password. Every item named like an environment variable in
  # upper case (for example SMTP_PASSWORD or S3_SECRET_ACCESS_KEY) is exported as
  # is and wins over the job's own settings. Values are JSON-quoted, so any
  # character, including line breaks, arrives unchanged.
  secrets_template = <<-EOT
    ${local.mysql_address_template}
    {{- with nomadVar "${local.secrets_var}" }}
    JWT_SECRET={{ .jwt_secret | toJSON }}
    MOCKLET_SECRET_KEY={{ .secret_key | toJSON }}
    MYSQL_DSN={{ printf "%s:%s@tcp(%s)/%s?%s" ${jsonencode(var.mysql_user)} .mysql_password $mysql ${jsonencode(var.mysql_database)} ${jsonencode(var.mysql_params)} | toJSON }}${local.oauth_secret_line}
    {{- range $k, $v := . }}{{ if regexMatch "^[A-Z_][A-Z0-9_]*$" $k }}
    {{ $k }}={{ $v | toJSON }}
    {{- end }}{{ end }}
    {{- end }}
  EOT
}

job "mocklet" {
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
        for_each = var.metrics ? ["metrics"] : []
        labels   = [port.value]
        content {
          to = 9090
        }
      }
      # Token exchange for the MCP server; never routed by the proxy.
      dynamic "port" {
        for_each = var.mcp_enabled ? ["internal"] : []
        labels   = [port.value]
        content {
          to = 8090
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

    # Lets the proxy stop routing to the allocation before the server stops
    # (the Traefik example watches the catalog, so a few seconds suffice).
    shutdown_delay = "10s"

    restart {
      attempts = 3
      interval = "10m"
      delay    = "15s"
      mode     = "delay"
    }

    dynamic "service" {
      for_each = var.metrics ? ["metrics"] : []
      content {
        name     = "${var.service_name}-metrics"
        port     = "metrics"
        provider = var.service_provider
        tags     = ["prometheus", "traefik.enable=false"]
      }
    }

    dynamic "service" {
      for_each = var.mcp_enabled ? ["internal"] : []
      content {
        name     = local.internal_service
        port     = "internal"
        provider = var.service_provider
        tags     = ["traefik.enable=false"]
      }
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
        ports = concat(["http"], var.metrics ? ["metrics"] : [], var.mcp_enabled ? ["internal"] : [])
      }

      env = merge(local.common_env, local.oauth_env, {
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
        # Spread restarts after a secrets change so that not every allocation
        # restarts at the same moment.
        splay = "60s"
      }

      kill_timeout = "30s"

      resources {
        cpu        = var.cpu
        memory     = var.memory
        memory_max = var.memory_max
      }
    }
  }

  # Remote MCP server (docs/mcp.md), only with mcp_enabled.
  dynamic "group" {
    for_each = local.mcp_groups
    labels   = [group.value]
    content {
      count = local.mcp_count

      network {
        port "http" {
          to = 8087
        }
      }

      shutdown_delay = "10s"

      service {
        name     = "${var.service_name}-mcp"
        port     = "http"
        provider = var.service_provider
        tags     = local.mcp_traefik_tags

        check {
          name     = "healthz"
          type     = "http"
          path     = "/healthz"
          interval = "10s"
          timeout  = "3s"
        }
      }

      task "mcp" {
        driver = "docker"

        config {
          image = var.mcp_image
          args  = ["--transport", "http"]
          ports = ["http"]
        }

        env = merge(var.mcp_env, {
          MCP_LISTEN          = ":8087"
          MCP_PUBLIC_URL      = local.mcp_public_url
          MCP_TRUSTED_PROXIES = var.trusted_proxies
          # Mocklet answers the API only for its own host name.
          MOCKLET_API_HOST   = var.domain
          OAUTH_ISSUER       = local.oauth_issuer
          MCP_UPLOAD_STORAGE = var.mcp_upload_storage
          # The allocation directory is writable by the image's non-root user.
          MCP_UPLOAD_DIR = "/alloc/data/mcp-uploads"
          REDIS_ADDR     = var.redis_addr
        })

        template {
          data        = local.mcp_template
          destination = "secrets/mcp.env"
          env         = true
          # New Mocklet addresses restart the task; splay spreads the restarts
          # of several MCP allocations.
          change_mode = "restart"
          splay       = "30s"
        }

        # In-flight tool calls take up to 55 seconds.
        kill_timeout = "65s"

        resources {
          cpu    = var.mcp_cpu
          memory = var.mcp_memory
        }
      }
    }
  }
}
