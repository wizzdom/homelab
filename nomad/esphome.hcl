job "esphome" {
  datacenters = ["dc1"]
  type        = "service"

  meta {
    domain = "esphome.wizzdom.xyz"
  }

  group "esphome" {
    count = 1

    network {
      mode = "host"
      port "http" {
        static = 6052
      }
    }

    service {
      name = "esphome"
      port = "http"

      check {
        type     = "tcp"
        interval = "60s"
        timeout  = "2s"
      }

      tags = [
        "caddy.enable=true",
        "caddy.http.routers.esphome.rule=Host(`${NOMAD_META_domain}`)",

        "gatus.enable=true",
        "gatus.group=tools",
        "gatus.url=https://${NOMAD_META_domain}/",
      ]
    }

    task "esphome" {
      driver = "docker"

      config {
        image        = "ghcr.io/esphome/esphome:2026.11"
        network_mode = "host"

        volumes = [
          "/mnt/storage/nomad/${NOMAD_JOB_NAME}/config:/config:rw",
          "/etc/localtime:/etc/localtime:ro",
        ]
      }

      template {
        destination = "secrets/dashboard.env"
        env         = true
        change_mode = "restart"
        data        = <<EOF
USERNAME={{ key "esphome/dashboard/username" }}
PASSWORD={{ key "esphome/dashboard/password" }}
EOF
      }

      resources {
        cpu        = 1000
        memory     = 800
        memory_max = 2048
      }
    }
  }
}
