# Example Traefik v3 ingress for Mocklet on Nomad: routes by the tags that
# mocklet.nomad.hcl registers and obtains a wildcard certificate with the
# ACME DNS-01 challenge (Cloudflare here; see the Traefik docs for other DNS
# providers). Runs on the host network on ports 80 and 443.
#
# Secrets come from the Nomad Variable nomad/jobs/traefik:
#   dns_api_token   DNS provider token that can edit the zone (required)
#   nomad_token     Nomad ACL token with read-job on the Mocklet namespace
#                   (only when Nomad ACLs are enabled)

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
  default = "traefik:v3.3"
}

variable "acme_email" {
  type        = string
  description = "Contact email for Let's Encrypt."
}

variable "dns_provider" {
  type        = string
  default     = "cloudflare"
  description = "Traefik/lego DNS provider code. Other providers need other environment variables in the template."
}

variable "acme_volume" {
  type        = string
  default     = "traefik-acme"
  description = "Host volume that keeps certificates across restarts."
}

variable "watch_namespace" {
  type        = string
  default     = "default"
  description = "Nomad namespace where Mocklet runs."
}

variable "node_constraint" {
  type        = string
  default     = ""
  description = "Optional node name to pin Traefik to the host that DNS points at."
}

job "traefik" {
  namespace   = var.namespace
  datacenters = var.datacenters
  type        = "service"

  group "traefik" {
    count = 1

    dynamic "constraint" {
      for_each = var.node_constraint == "" ? [] : [var.node_constraint]
      content {
        attribute = "$${node.unique.name}"
        value     = constraint.value
      }
    }

    network {
      port "http" {
        static = 80
      }
      port "https" {
        static = 443
      }
    }

    volume "acme" {
      type      = "host"
      source    = var.acme_volume
      read_only = false
    }

    task "traefik" {
      driver = "docker"

      config {
        image        = var.image
        network_mode = "host"
        args = [
          "--entrypoints.web.address=:80",
          "--entrypoints.web.http.redirections.entrypoint.to=websecure",
          "--entrypoints.web.http.redirections.entrypoint.scheme=https",
          "--entrypoints.websecure.address=:443",
          # Mocklet accepts HAR uploads up to 110 MiB; Traefik has no body limit by default.
          "--entrypoints.websecure.transport.respondingTimeouts.readTimeout=120s",
          "--providers.nomad=true",
          "--providers.nomad.exposedByDefault=false",
          # Watch the catalog instead of polling every 15s, so stopping allocations
          # leave the routing table within their shutdown_delay.
          "--providers.nomad.watch=true",
          "--providers.nomad.namespaces=${var.watch_namespace}",
          "--providers.nomad.endpoint.address=http://127.0.0.1:4646",
          "--certificatesresolvers.letsencrypt.acme.email=${var.acme_email}",
          "--certificatesresolvers.letsencrypt.acme.storage=/acme/acme.json",
          "--certificatesresolvers.letsencrypt.acme.dnschallenge.provider=${var.dns_provider}",
          "--log.level=INFO",
        ]
      }

      volume_mount {
        volume      = "acme"
        destination = "/acme"
        read_only   = false
      }

      template {
        data        = <<-EOT
          {{- with nomadVar "nomad/jobs/traefik" }}
          CF_DNS_API_TOKEN={{ .dns_api_token | toJSON }}
          {{- if .nomad_token }}
          NOMAD_TOKEN={{ .nomad_token | toJSON }}
          {{- end }}
          {{- end }}
        EOT
        destination = "secrets/traefik.env"
        env         = true
        change_mode = "restart"
      }

      resources {
        cpu    = 200
        memory = 256
      }
    }
  }
}
