# Example MySQL 8.4 for evaluating Mocklet on Nomad: one allocation on a host
# volume, registered as the Nomad service that mocklet.nomad.hcl looks up.
# For production, prefer a managed or replicated MySQL with backups and point
# mocklet.nomad.hcl at it with mysql_address.
#
# Passwords come from the Nomad Variable nomad/jobs/mocklet-mysql
# (scripts/init-variables.sh --with-mysql creates it).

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
  default = "mysql:8.4"
}

variable "service_name" {
  type    = string
  default = "mocklet-mysql"
}

variable "service_provider" {
  type        = string
  default     = "nomad"
  description = "Where to register the service: nomad or consul. Match mocklet.nomad.hcl."
  validation {
    condition     = contains(["nomad", "consul"], var.service_provider)
    error_message = "Set service_provider to nomad or consul."
  }
}

variable "data_volume" {
  type        = string
  default     = "mocklet-mysql"
  description = "Host volume for /var/lib/mysql."
}

variable "database" {
  type    = string
  default = "mocklet"
}

variable "user" {
  type    = string
  default = "mocklet"
}

variable "memory" {
  type    = number
  default = 1024
}

job "mocklet-mysql" {
  namespace   = var.namespace
  datacenters = var.datacenters
  type        = "service"

  group "mysql" {
    count = 1

    network {
      port "db" {
        to = 3306
      }
    }

    volume "data" {
      type      = "host"
      source    = var.data_volume
      read_only = false
    }

    restart {
      attempts = 5
      interval = "10m"
      delay    = "15s"
      mode     = "delay"
    }

    service {
      name     = var.service_name
      port     = "db"
      provider = var.service_provider

      check {
        name     = "tcp"
        type     = "tcp"
        interval = "10s"
        timeout  = "3s"
      }
    }

    task "mysql" {
      driver = "docker"

      config {
        image = var.image
        ports = ["db"]
        args  = ["--character-set-server=utf8mb4", "--collation-server=utf8mb4_0900_ai_ci"]
      }

      volume_mount {
        volume      = "data"
        destination = "/var/lib/mysql"
        read_only   = false
      }

      env {
        MYSQL_DATABASE = var.database
        MYSQL_USER     = var.user
      }

      template {
        data        = <<-EOT
          {{- with nomadVar "nomad/jobs/mocklet-mysql" }}
          MYSQL_PASSWORD={{ .mysql_password | toJSON }}
          MYSQL_ROOT_PASSWORD={{ .mysql_root_password | toJSON }}
          {{- end }}
        EOT
        destination = "secrets/mysql.env"
        env         = true
        # The passwords only apply when the data directory is initialised.
        change_mode = "noop"
      }

      kill_timeout = "60s"

      resources {
        cpu    = 500
        memory = var.memory
      }
    }
  }
}
