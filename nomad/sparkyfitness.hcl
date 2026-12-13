job "sparkyfitness" {
  datacenters = ["dc1"]
  type        = "service"

  meta {
    domain = "sparky.wizzdom.xyz"
  }

  group "sparkyfitness" {
    count = 1
    disconnect {
      stop_on_client_after = "1m"
    }
    shutdown_delay = "10s"

    network {
      mode = "bridge"
      port "http" {
        to = 80
      }
    }

    service {
      name = "sparkyfitness"
      port = "http"

      check {
        type     = "http"
        path     = "/api/health"
        interval = "30s"
        timeout  = "2s"
      }

      tags = [
        "caddy.enable=true",
        "caddy.http.routers.sparkyfitness.rule=Host(`${NOMAD_META_domain}`)",

        "gatus.enable=true",
        "gatus.group=productivity",
        "gatus.url=https://${NOMAD_META_domain}/",
      ]
    }

    update {
      max_parallel     = 1
      min_healthy_time = "15s"
      healthy_deadline = "5m" # first boot runs migrations
    }

    task "server" {
      driver       = "docker"
      kill_timeout = "20s"

      config {
        image      = "codewithcj/sparkyfitness_server:latest"
        force_pull = true

        volumes = [
          "/mnt/storage/nomad/${NOMAD_JOB_NAME}/uploads:/app/SparkyFitnessServer/uploads:rw",
          "/mnt/storage/nomad/${NOMAD_JOB_NAME}/backup:/app/SparkyFitnessServer/backup:rw",
          "/etc/localtime:/etc/localtime:ro",
        ]
      }

      template {
        destination = "secrets/sparkyfitness.env"
        env         = true
        change_mode = "restart"
        data        = <<EOF
SPARKY_FITNESS_DB_HOST=master.postgres.service.consul
SPARKY_FITNESS_DB_PORT=5432
SPARKY_FITNESS_DB_NAME={{ key "sparkyfitness/db/name" }}
SPARKY_FITNESS_DB_USER={{ key "sparkyfitness/db/user" }}
SPARKY_FITNESS_DB_PASSWORD={{ key "sparkyfitness/db/password" }}
SPARKY_FITNESS_APP_DB_USER={{ key "sparkyfitness/db/app_user" }}
SPARKY_FITNESS_APP_DB_PASSWORD={{ key "sparkyfitness/db/app_password" }}

SPARKY_FITNESS_ADMIN_EMAIL="dom@wizzdom.xyz"

SPARKY_FITNESS_API_ENCRYPTION_KEY={{ key "sparkyfitness/api_encryption_key" }}
BETTER_AUTH_SECRET={{ key "sparkyfitness/better_auth_secret" }}

# SPARKY_FITNESS_EMAIL_HOST={{ key "sparkyfitness/smtp/host" }}
# SPARKY_FITNESS_EMAIL_PORT=465
# SPARKY_FITNESS_EMAIL_SECURE=true
# SPARKY_FITNESS_EMAIL_USER={{ key "sparkyfitness/smtp/name" }}
# SPARKY_FITNESS_EMAIL_PASS={{ key "sparkyfitness/smtp/password" }}
# SPARKY_FITNESS_EMAIL_FROM={{ key "sparkyfitness/smtp/from" }}
EOF
      }

      env {
        SPARKY_FITNESS_FRONTEND_URL = "https://${NOMAD_META_domain}"
        SPARKY_FITNESS_SERVER_PORT  = "3010"
        NODE_ENV                    = "production"
        SPARKY_FITNESS_LOG_LEVEL    = "ERROR"
        TZ                          = "Europe/Dublin"

        SPARKY_FITNESS_DISABLE_SIGNUP = "true"

        SPARKY_FITNESS_TRUSTED_PROXY_HOPS = "2"

        GARMIN_MICROSERVICE_URL = ""
      }

      restart {
        attempts = 10
        interval = "5m"
        delay    = "20s"
        mode     = "delay"
      }

      resources {
        cpu        = 300
        memory     = 512
        memory_max = 1024
      }
    }

    task "frontend" {
      driver = "docker"

      config {
        image      = "codewithcj/sparkyfitness:latest"
        force_pull = true
        ports      = ["http"]
      }

      env {
        SPARKY_FITNESS_FRONTEND_URL = "https://${NOMAD_META_domain}"
        SPARKY_FITNESS_SERVER_HOST  = "127.0.0.1"
        SPARKY_FITNESS_SERVER_PORT  = "3010"
        NGINX_LISTEN_PORT           = "80"
        NGINX_RATE_LIMIT            = "5r/s"
        TZ                          = "Europe/Dublin"
      }

      resources {
        cpu        = 100
        memory     = 50
        memory_max = 200
      }
    }

    task "db-init" {
      driver = "docker"

      lifecycle {
        hook    = "prestart"
        sidecar = false
      }

      config {
        image   = "postgres:18-alpine"
        command = "/bin/sh"
        args    = ["/local/init-db.sh"]
      }

      template {
        destination = "local/init-db.sh"
        perms       = "0755"
        data        = <<EOH
#!/bin/sh
set -eu

DB_NAME="{{ key "sparkyfitness/db/name" }}"
DB_USER="{{ key "sparkyfitness/db/user" }}"
DB_PASS="{{ key "sparkyfitness/db/password" }}"
PG_SUPERUSER="{{ key "postgres/superuser/name" }}"
PGHOST="master.postgres.service.consul"
PGPORT="5432"

PSQL="psql -v ON_ERROR_STOP=1 -U $PG_SUPERUSER -h $PGHOST -p $PGPORT"

# SparkyFitness uses two roles: DB_USER owns the schema and runs migrations,
# and the server creates the restricted app role (APP_DB_USER) itself on
# first boot, so DB_USER needs CREATEROLE.
echo "==> Creating owner role..."
$PSQL <<EOSQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$DB_USER') THEN
    CREATE ROLE $DB_USER WITH LOGIN CREATEROLE PASSWORD '$DB_PASS';
  END IF;
END
\$\$;
EOSQL

echo "==> Creating database..."
if ! $PSQL -tc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'" | grep -q 1; then
  $PSQL -c "CREATE DATABASE $DB_NAME OWNER $DB_USER;"
fi

echo "==> Granting schema rights..."
$PSQL -d "$DB_NAME" -c "GRANT ALL ON SCHEMA public TO $DB_USER;"

echo "==> DB init done."
EOH
      }

      template {
        destination = "local/pgpass"
        perms       = "0600"
        data        = <<EOH
master.postgres.service.consul:5432:*:{{ key "postgres/superuser/name" }}:{{ key "postgres/superuser/password" }}
EOH
      }

      env {
        PGPASSFILE = "/local/pgpass"
      }

      resources {
        cpu    = 50
        memory = 64
      }
    }
  }
}
