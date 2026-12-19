#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
umask 077
if [ -L .env ]; then
    echo "Refusing to replace a symlinked .env. Use a regular file instead." >&2
    exit 1
fi
if [ ! -f .env ]; then
    cp .env.example .env
fi
chmod 600 .env

# Treat .env as data. Replace it only after OpenSSL has generated every key.
tmp=$(mktemp .env.XXXXXX)
trap 'rm -f "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

while IFS= read -r line || [ -n "$line" ]; do
    line=$(printf '%s' "$line" | tr -d '\r')
    case "$line" in
        *=*[![:space:]]*) ;; # Preserve any value with a non-whitespace character.
        JWT_SECRET=*|MYSQL_PASSWORD=*|MYSQL_ROOT_PASSWORD=*)
            secret=$(openssl rand -hex 32)
            line=${line%%=*}=$secret
            ;;
        MOCKLET_SECRET_KEY=*)
            secret=$(openssl rand -base64 32)
            line=MOCKLET_SECRET_KEY=$secret
            ;;
        MOCKLET_MCP_INTERNAL_TOKEN=*|MCP_UPLOAD_HMAC_KEY=*)
            secret=$(openssl rand -hex 32)
            line=${line%%=*}=$secret
            ;;
    esac
    printf '%s\n' "$line"
done < .env > "$tmp"
# A .env from an older release lacks the MCP keys: add them, so enabling the
# remote MCP server later needs no extra step.
for key in MOCKLET_MCP_INTERNAL_TOKEN MCP_UPLOAD_HMAC_KEY; do
    if ! grep -q "^$key=" "$tmp"; then
        printf '%s=%s\n' "$key" "$(openssl rand -hex 32)" >> "$tmp"
    fi
done
mv "$tmp" .env

cat <<'STEPS'
In compose/, edit .env and set MOCKLET_DOMAIN.
For bundled HTTPS, set CADDY_DNS_TOKEN and run docker compose --profile caddy up -d
For a reverse proxy on this host, set MOCKLET_TRUSTED_PROXIES and run docker compose up -d
Find the first admin token with docker compose logs mocklet | grep -i "setup token"
Open https://<your-domain>/setup and keep the token private.
Optional remote MCP server for AI clients: see docs/mcp.md.
STEPS
