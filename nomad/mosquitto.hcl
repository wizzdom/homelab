job "mosquitto" {
  datacenters = ["dc1"]
  type        = "service"

  group "mosquitto" {
    count = 1

    network {
      port "mqtt" {
        static = 1883
        to     = 1883
      }
    }

    service {
      name = "mosquitto"
      port = "mqtt"

      check {
        type     = "tcp"
        interval = "30s"
        timeout  = "2s"
      }
    }

    task "mosquitto" {
      driver = "docker"

      config {
        image = "eclipse-mosquitto:2.1-alpine"
        ports = ["mqtt"]
        args  = ["mosquitto", "-c", "/local/mosquitto.conf"]

        volumes = [
          "/mnt/storage/nomad/${NOMAD_JOB_NAME}/data:/mosquitto/data:rw",
        ]
      }

      template {
        destination = "local/mosquitto.conf"
        change_mode = "restart"
        data        = <<EOF
listener 1883
allow_anonymous false
password_file /secrets/passwd

persistence true
persistence_location /mosquitto/data/

log_dest stdout
log_type error
log_type warning
log_type notice
EOF
      }

      template {
        destination   = "secrets/passwd"
        perms         = "0600"
        uid           = 1883
        gid           = 1883
        change_mode   = "signal"
        change_signal = "SIGHUP"
        data          = <<EOF
{{ range ls "mqtt/hash" }}{{ .Key }}:{{ .Value }}
{{ end }}
EOF
      }

      resources {
        cpu    = 100
        memory = 64
      }
    }
  }
}
