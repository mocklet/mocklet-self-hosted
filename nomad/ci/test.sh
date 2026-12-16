#!/bin/sh
# Checks the Nomad job files against a throwaway `nomad agent -dev`:
# formatting, validation (including the failure guards), the secrets script and
# the rendered environment of the Mocklet tasks. Docker is not needed: a copy of
# the job runs `env` with the raw_exec driver instead of the server image.
#
# Usage: nomad/ci/test.sh   (from the repository root; needs nomad and openssl)
set -eu

work=$(mktemp -d)
agent_pid=
cleanup() {
    if [ -n "$agent_pid" ]; then
        kill "$agent_pid" 2>/dev/null || true
        wait "$agent_pid" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# Never talk to a real cluster from the caller's environment.
unset NOMAD_TOKEN NOMAD_CLIENT_CERT NOMAD_CLIENT_KEY NOMAD_CACERT NOMAD_SKIP_VERIFY NOMAD_NAMESPACE NOMAD_REGION
port=${NOMAD_TEST_PORT:-14646}
export NOMAD_ADDR="http://127.0.0.1:$port"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

echo "--- nomad fmt"
nomad fmt -check -recursive nomad/ || fail "run nomad fmt -recursive nomad/"

mkdir -p "$work/data" "$work/vol"
cat > "$work/agent.hcl" <<EOF
data_dir = "$work/data"
ports {
  http = $port
  rpc  = $((port + 1))
  serf = $((port + 2))
}
client {
  host_volume "mocklet-data" {
    path = "$work/vol"
  }
}
plugin "raw_exec" {
  config {
    enabled = true
  }
}
EOF
nomad agent -dev -bind=127.0.0.1 -config="$work/agent.hcl" > "$work/agent.log" 2>&1 &
agent_pid=$!

i=0
until nomad node status 2>/dev/null | grep -q ready; do
    i=$((i + 1))
    if [ "$i" -ge 60 ]; then
        cat "$work/agent.log" >&2
        fail "nomad agent did not start"
    fi
    sleep 1
done

vars="nomad/mocklet.vars.hcl.example"

echo "--- validate"
nomad job validate -var-file="$vars" nomad/mocklet.nomad.hcl
nomad job validate -var-file="$vars" -var http_port=8080 -var traefik=false nomad/mocklet.nomad.hcl
nomad job validate -var-file="$vars" -var metrics=true nomad/mocklet.nomad.hcl
nomad job validate -var-file="$vars" -var count=2 -var redis_addr=redis:6379 -var har_storage=s3 nomad/mocklet.nomad.hcl
nomad job validate nomad/mysql.nomad.hcl
nomad job validate -var acme_email=ops@example.com nomad/traefik.nomad.hcl

expect_invalid() {
    reason=$1
    shift
    if nomad job validate "$@" >"$work/out" 2>&1; then
        fail "expected validation to fail: $reason"
    fi
}
expect_invalid "count > 1 without Redis and S3" -var-file="$vars" -var count=2 nomad/mocklet.nomad.hcl
expect_invalid "count > 1 without S3" -var-file="$vars" -var count=2 -var redis_addr=redis:6379 nomad/mocklet.nomad.hcl
expect_invalid "invalid domain" -var-file="$vars" -var domain=Not_A_Domain nomad/mocklet.nomad.hcl
expect_invalid "invalid trusted_proxies" -var-file="$vars" -var trusted_proxies=proxy nomad/mocklet.nomad.hcl
expect_invalid "unknown har_storage" -var-file="$vars" -var har_storage=nfs nomad/mocklet.nomad.hcl

echo "--- init-variables.sh"
./nomad/scripts/init-variables.sh --with-mysql > "$work/out"
if ./nomad/scripts/init-variables.sh > "$work/out" 2>&1; then
    fail "init-variables.sh overwrote an existing variable"
fi
nomad var get -out=json nomad/jobs/mocklet > "$work/var.json"
for item in jwt_secret secret_key mysql_password; do
    value=$(nomad var get -item="$item" nomad/jobs/mocklet)
    [ -n "$value" ] || fail "init-variables.sh did not create $item"
done
[ "$(nomad var get -item=mysql_password nomad/jobs/mocklet)" = "$(nomad var get -item=mysql_password nomad/jobs/mocklet-mysql)" ] ||
    fail "MySQL passwords differ between the variables"

# Known values for the render check: a password with DSN-special characters,
# an upper-case item that must be exported and a lower-case one that must not.
# shellcheck disable=SC2016 # literal $HOME must reach the server unexpanded
nomad var put -force -out=none nomad/jobs/mocklet \
    jwt_secret=jwt-test secret_key=key-test 'mysql_password=p@ss:w/rd"\x y ' \
    'SMTP_PASSWORD=sm"tp\ $HOME <&>' lower_item=ignored BAD-NAME=ignored > /dev/null

echo "--- render"
# A stand-in for the MySQL service the job looks up.
cat > "$work/fake-mysql.nomad.hcl" <<'EOF'
job "fake-mysql" {
  group "db" {
    network {
      port "db" {}
    }
    service {
      name     = "mocklet-mysql"
      port     = "db"
      provider = "nomad"
    }
    task "db" {
      driver = "raw_exec"
      config {
        command = "/bin/sleep"
        args    = ["600"]
      }
    }
  }
}
EOF
nomad job run -detach "$work/fake-mysql.nomad.hcl" > /dev/null

# Same job, but each task writes its environment to the shared alloc directory.
# $${...} is HCL's escape for a literal ${...}, expanded by Nomad at runtime.
# shellcheck disable=SC2016
sed -e 's/driver = "docker"/driver = "raw_exec"/' \
    -e 's|image = var.image|command = "/bin/sh"|' \
    -e 's|args  = \["migrate"\]|args = ["-c", "env > $${NOMAD_ALLOC_DIR}/migrate.env"]|' \
    -e 's|args  = \["serve", "--role=all"\]|args = ["-c", "env > $${NOMAD_ALLOC_DIR}/server.env; sleep 600"]|' \
    -e '/ports = \["http"\]/d' \
    nomad/mocklet.nomad.hcl > "$work/mocklet-test.nomad.hcl"
grep -q 'driver = "docker"' "$work/mocklet-test.nomad.hcl" && fail "test job still uses the docker driver"
# raw_exec has no host volumes, so render with S3 storage.
nomad job run -detach -var-file="$vars" -var har_storage=s3 -var mock_domain=mocks.example.net \
    "$work/mocklet-test.nomad.hcl" > /dev/null

# wait_for_server_env OLD_IDS: prints the server.env of a running allocation
# whose ID is not in OLD_IDS.
wait_for_server_env() {
    i=0
    while :; do
        for id in $(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{println .ID}}{{end}}{{end}}' mocklet); do
            case " $1 " in *" $id "*) continue ;; esac
            f="$work/data/alloc/$id/alloc/server.env"
            if [ -s "$f" ]; then
                echo "$f"
                return 0
            fi
        done
        i=$((i + 1))
        if [ "$i" -ge 90 ]; then
            nomad job status mocklet >&2 || true
            for a in $(nomad job allocs -t '{{range .}}{{.ID}} {{end}}' mocklet); do
                nomad alloc status "$a" >&2 || true
            done
            fail "the server task did not start"
        fi
        sleep 1
    done
}
env_file=$(wait_for_server_env "")
migrate_file=$(dirname "$env_file")/migrate.env
[ -s "$migrate_file" ] || fail "the migrate task did not run before the server"

mysql_addr=$(nomad service info -t '{{range .}}{{.Address}}:{{.Port}}{{end}}' mocklet-mysql)
expect_line() {
    grep -qxF "$2" "$1" || fail "$(basename "$1") lacks: $2"
}
for f in "$migrate_file" "$env_file"; do
    expect_line "$f" "MODE=Prod"
    expect_line "$f" "MOCKLET_DISTRIBUTION=nomad"
    expect_line "$f" "MOCKLET_DOMAIN=mocklet.example.com"
    expect_line "$f" "MOCKLET_MOCK_DOMAIN=mocks.example.net"
    expect_line "$f" "APP_PUBLIC_URL=https://mocklet.example.com"
    expect_line "$f" "HAR_STORAGE=s3"
    expect_line "$f" "MOCKLET_REDIS=off"
    expect_line "$f" "JWT_SECRET=jwt-test"
    expect_line "$f" "MOCKLET_SECRET_KEY=key-test"
    expect_line "$f" "MYSQL_DSN=mocklet:p@ss:w/rd\"\\x y @tcp($mysql_addr)/mocklet?parseTime=true"
    # shellcheck disable=SC2016 # literal $HOME must not be expanded
    expect_line "$f" 'SMTP_PASSWORD=sm"tp\ $HOME <&>'
    if grep -q -e '^lower_item=' -e '^BAD-NAME=' "$f"; then
        fail "$(basename "$f") exports an item that is not an upper-case variable name"
    fi
done
expect_line "$migrate_file" "MOCKLET_MIGRATE_DB_WAIT=3m"
expect_line "$env_file" "MOCKLET_AUTO_MIGRATE=false"

echo "--- service tags"
nomad service info -t '{{range .}}{{range .Tags}}{{println .}}{{end}}{{end}}' mocklet > "$work/tags"
expect_line "$work/tags" "traefik.enable=true"
# shellcheck disable=SC2016 # backticks are part of the Traefik rule
expect_line "$work/tags" 'traefik.http.routers.mocklet.rule=Host(`mocklet.example.com`) || Host(`api.mocklet.example.com`) || Host(`app.mocklet.example.com`) || HostRegexp(`^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.mocks\.example\.net$`)'
expect_line "$work/tags" "traefik.http.routers.mocklet.tls.domains[0].sans=*.mocklet.example.com,*.mocks.example.net"

echo "--- missing MySQL service"
old_ids=$(nomad job allocs -t '{{range .}}{{.ID}} {{end}}' mocklet)
nomad job run -detach -var-file="$vars" -var har_storage=s3 -var mysql_service=missing-db \
    "$work/mocklet-test.nomad.hcl" > /dev/null
env_file=$(wait_for_server_env "$old_ids")
expect_line "$env_file" "MYSQL_DSN=mocklet:p@ss:w/rd\"\\x y @tcp(mysql-service-missing-db-not-found:3306)/mocklet?parseTime=true"

echo "OK"
