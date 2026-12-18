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
nomad job validate -var-file="$vars" -var mcp_enabled=true nomad/mocklet.nomad.hcl
nomad job validate -var-file="$vars" -var mcp_enabled=true -var traefik=false -var service_provider=consul nomad/mocklet.nomad.hcl
nomad job validate -var-file="$vars" -var mcp_enabled=true -var mcp_count=2 -var redis_addr=redis:6379 \
    -var mcp_upload_storage=s3 -var mcp_s3_bucket=mcp-uploads nomad/mocklet.nomad.hcl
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
expect_invalid "mcp_count > 1 without Redis and S3" -var-file="$vars" -var mcp_enabled=true -var mcp_count=2 nomad/mocklet.nomad.hcl
expect_invalid "mcp_count > 1 without S3 uploads" -var-file="$vars" -var mcp_enabled=true -var mcp_count=2 \
    -var redis_addr=redis:6379 nomad/mocklet.nomad.hcl
expect_invalid "unknown mcp_upload_storage" -var-file="$vars" -var mcp_upload_storage=nfs nomad/mocklet.nomad.hcl

echo "--- init-variables.sh"
./nomad/scripts/init-variables.sh --with-mysql > "$work/out"
if ./nomad/scripts/init-variables.sh > "$work/out" 2>&1; then
    fail "init-variables.sh overwrote an existing variable"
fi
nomad var get -out=json nomad/jobs/mocklet > "$work/var.json"
for item in jwt_secret secret_key mysql_password mcp_internal_token mcp_upload_hmac_key; do
    value=$(nomad var get -item="$item" nomad/jobs/mocklet)
    [ -n "$value" ] || fail "init-variables.sh did not create $item"
done
[ "$(nomad var get -item=mysql_password nomad/jobs/mocklet)" = "$(nomad var get -item=mysql_password nomad/jobs/mocklet-mysql)" ] ||
    fail "MySQL passwords differ between the variables"

# --add-mcp on a variable from an older release: adds both items, keeps the
# others and refuses to run twice.
nomad var put -force -out=none nomad/jobs/mocklet jwt_secret=jwt-old secret_key=key-old 'mysql_password=p w"d' > /dev/null
./nomad/scripts/init-variables.sh --add-mcp > "$work/out"
[ "$(nomad var get -item=mysql_password nomad/jobs/mocklet)" = 'p w"d' ] || fail "--add-mcp changed an existing item"
for item in mcp_internal_token mcp_upload_hmac_key; do
    value=$(nomad var get -item="$item" nomad/jobs/mocklet)
    [ "${#value}" -eq 64 ] || fail "--add-mcp did not add $item"
done
if ./nomad/scripts/init-variables.sh --add-mcp > "$work/out" 2>&1; then
    fail "--add-mcp ran twice"
fi

# Known values for the render check: a password with DSN-special characters,
# an upper-case item that must be exported and a lower-case one that must not.
# shellcheck disable=SC2016 # literal $HOME must reach the server unexpanded
nomad var put -force -out=none nomad/jobs/mocklet \
    jwt_secret=jwt-test secret_key=key-test 'mysql_password=p@ss:w/rd"\x y ' \
    'SMTP_PASSWORD=sm"tp\ $HOME <&>' lower_item=ignored BAD-NAME=ignored \
    mcp_internal_token=tok-test mcp_upload_hmac_key=hmac-test S3_BUCKET=har-bucket > /dev/null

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
    -e 's|image = var.mcp_image|command = "/bin/sh"|' \
    -e 's|args  = \["--transport", "http"\]|args = ["-c", "env > $${NOMAD_ALLOC_DIR}/mcp.env; sleep 600"]|' \
    -e '/^ *ports = /d' \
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
# Off by default: no OAuth server, no token-exchange listener, no MCP group.
if grep -q -e '^MOCKLET_OAUTH=' -e '^MOCKLET_INTERNAL_ADDR=' -e '^MOCKLET_MCP_INTERNAL_TOKEN=' "$env_file"; then
    fail "server.env enables the OAuth server without mcp_enabled"
fi
nomad job status mocklet | grep -q '^mcp ' && fail "the mcp group runs without mcp_enabled"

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

echo "--- remote MCP server"
# wait_for_alloc_file NAME OLD_IDS: like wait_for_server_env for another file.
wait_for_alloc_file() {
    i=0
    while :; do
        for id in $(nomad job allocs -t '{{range .}}{{if eq .ClientStatus "running"}}{{println .ID}}{{end}}{{end}}' mocklet); do
            case " $2 " in *" $id "*) continue ;; esac
            f="$work/data/alloc/$id/alloc/$1"
            if [ -s "$f" ]; then
                echo "$f"
                return 0
            fi
        done
        i=$((i + 1))
        [ "$i" -lt 90 ] || fail "no allocation wrote $1"
        sleep 1
    done
}
old_ids=$(nomad job allocs -t '{{range .}}{{.ID}} {{end}}' mocklet)
nomad job run -detach -var-file="$vars" -var har_storage=s3 -var mcp_enabled=true \
    -var mcp_upload_storage=s3 -var mcp_s3_bucket=mcp-bucket "$work/mocklet-test.nomad.hcl" > /dev/null
env_file=$(wait_for_alloc_file server.env "$old_ids")
expect_line "$env_file" "MOCKLET_OAUTH=on"
expect_line "$env_file" "MOCKLET_INTERNAL_ADDR=:8090"
expect_line "$env_file" "MOCKLET_MCP_INTERNAL_TOKEN=tok-test"
expect_line "$env_file" "OAUTH_ISSUER=https://mocklet.example.com"
expect_line "$env_file" "MCP_RESOURCE_URL=https://mocklet.example.com/mcp"
expect_line "$env_file" "OAUTH_CONSENT_URL=https://mocklet.example.com/oauth/consent"
# The MCP template looks up the token-exchange service, which registers with
# the new server allocation: wait for a render that found it (the template
# restarts the task after up to 30 seconds of splay).
i=0
until internal=$(nomad service info -t '{{range .}}{{.Address}}:{{.Port}}{{end}}' mocklet-internal 2>/dev/null) && [ -n "$internal" ]; do
    i=$((i + 1))
    [ "$i" -lt 60 ] || fail "mocklet-internal was not registered"
    sleep 1
done
i=0
while :; do
    mcp_file=$(wait_for_alloc_file mcp.env "$old_ids")
    grep -qxF "MOCKLET_AUTH_INTERNAL_URL=http://$internal" "$mcp_file" && break
    i=$((i + 1))
    [ "$i" -lt 120 ] || fail "mcp.env lacks MOCKLET_AUTH_INTERNAL_URL=http://$internal: $(grep AUTH_INTERNAL "$mcp_file")"
    sleep 1
done
expect_line "$mcp_file" "OAUTH_JWKS_URL=http://$internal/.well-known/jwks.json"
expect_line "$mcp_file" "MOCKLET_MCP_INTERNAL_TOKEN=tok-test"
expect_line "$mcp_file" "MCP_UPLOAD_HMAC_KEY=hmac-test"
expect_line "$mcp_file" "MCP_PUBLIC_URL=https://mocklet.example.com/mcp"
api=$(nomad service info -t '{{range .}}{{.Address}}:{{.Port}}{{end}}' mocklet 2>/dev/null | head -n 1)
[ -n "$api" ] || fail "the mocklet service is not registered"
expect_line "$mcp_file" "MOCKLET_API_URL=http://$api"
expect_line "$mcp_file" "MOCKLET_API_HOST=mocklet.example.com"
if grep -q '^MCP_ALLOWED_HOSTS=' "$mcp_file"; then
    fail "mcp.env sets MCP_ALLOWED_HOSTS"
fi
expect_line "$mcp_file" "OAUTH_ISSUER=https://mocklet.example.com"
expect_line "$mcp_file" "MCP_UPLOAD_STORAGE=s3"
expect_line "$mcp_file" "S3_BUCKET=mcp-bucket"
if grep -q -e '^JWT_SECRET=' -e '^MYSQL_DSN=' -e '^SMTP_PASSWORD=' "$mcp_file"; then
    fail "mcp.env exports a server secret"
fi
nomad service info -t '{{range .}}{{range .Tags}}{{println .}}{{end}}{{end}}' mocklet-mcp > "$work/mcp-tags"
# shellcheck disable=SC2016 # backticks are part of the Traefik rule
expect_line "$work/mcp-tags" 'traefik.http.routers.mocklet-mcp.rule=Host(`mocklet.example.com`) && (Path(`/mcp`) || PathPrefix(`/mcp/`) || PathPrefix(`/uploads/`) || PathPrefix(`/downloads/`) || Path(`/.well-known/oauth-protected-resource`) || PathPrefix(`/.well-known/oauth-protected-resource/`))'
expect_line "$work/mcp-tags" "traefik.http.routers.mocklet-mcp.priority=10000"
nomad service info -t '{{range .}}{{range .Tags}}{{println .}}{{end}}{{end}}' mocklet-internal > "$work/internal-tags"
expect_line "$work/internal-tags" "traefik.enable=false"

echo "OK"
