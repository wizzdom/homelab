job "zigbee2mqtt" {
  datacenters = ["dc1"]
  type        = "service"

  meta {
    domain = "z2m.wizzdom.xyz"
  }

  group "zigbee2mqtt" {
    count = 1

    disconnect {
      stop_on_client_after = "15s"
    }

    network {
      port "http" {
        to = 8080
      }
    }

    service {
      name = "zigbee2mqtt"
      port = "http"

      check {
        type     = "http"
        path     = "/"
        interval = "60s"
        timeout  = "2s"
      }

      tags = [
        "caddy.enable=true",
        "caddy.http.routers.zigbee2mqtt.rule=Host(`${NOMAD_META_domain}`)",

        "gatus.enable=true",
        "gatus.group=tools",
        "gatus.url=https://${NOMAD_META_domain}/",
      ]
    }

    task "zigbee2mqtt" {
      driver = "docker"

      config {
        image = "ghcr.io/koenkk/zigbee2mqtt:2.14"
        ports = ["http"]
        # force_pull = true

        volumes = [
          "/mnt/storage/nomad/${NOMAD_JOB_NAME}/data:/app/data:rw",
          "/etc/localtime:/etc/localtime:ro",
        ]
      }

      template {
        destination = "secrets/z2m.env"
        env         = true
        change_mode = "restart"
        data        = <<EOF
ZIGBEE2MQTT_CONFIG_MQTT_USER=zigbee2mqtt
ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD={{ key "mqtt/password/zigbee2mqtt" }}
ZIGBEE2MQTT_CONFIG_FRONTEND_AUTH_TOKEN={{ key "zigbee2mqtt/frontend/auth_token" }}
EOF
      }

      resources {
        cpu    = 300
        memory = 512
      }
    }
  }
}
