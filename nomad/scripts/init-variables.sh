#!/bin/sh
# Create the Nomad Variables that hold Mocklet's secrets.
#
# Usage: init-variables.sh [--with-mysql] | --add-mcp
#
#   Creates nomad/jobs/mocklet, which only the mocklet job can read.
#   --with-mysql  Also creates nomad/jobs/mocklet-mysql for the example MySQL job
#                 (mysql.nomad.hcl) with the same application password.
#   --add-mcp     Adds the remote MCP server's items (mcp_internal_token,
#                 mcp_upload_hmac_key) to an existing nomad/jobs/mocklet.
#
# Uses the nomad CLI's usual settings (NOMAD_ADDR, NOMAD_TOKEN, NOMAD_NAMESPACE).
# Secrets are passed on standard input, so they never appear in the process list,
# and are never printed. Existing variables are left untouched, except that
# --add-mcp adds two items.
set -eu

with_mysql=false
add_mcp=false
for arg in "$@"; do
    case "$arg" in
        --with-mysql) with_mysql=true ;;
        --add-mcp) add_mcp=true ;;
        -h|--help)
            sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

command -v nomad >/dev/null || { echo "The nomad CLI is required." >&2; exit 1; }
command -v openssl >/dev/null || { echo "openssl is required." >&2; exit 1; }

app_path="nomad/jobs/mocklet"
mysql_path="nomad/jobs/mocklet-mysql"

exists() {
    nomad var get "$1" >/dev/null 2>&1
}

# put PATH: reads a JSON object of items on stdin. -check-index=0 refuses to
# overwrite a variable created in the meantime.
put() {
    nomad var put -in=json -out=none -check-index=0 "$1" -
}

if $add_mcp; then
    if $with_mysql; then
        echo "--add-mcp cannot be combined with --with-mysql." >&2
        exit 2
    fi
    if ! current=$(nomad var get -out=json "$app_path" 2>/dev/null); then
        echo "$app_path does not exist; run this script without --add-mcp first." >&2
        exit 1
    fi
    if printf '%s\n' "$current" | grep -q -e '"mcp_internal_token"' -e '"mcp_upload_hmac_key"'; then
        echo "$app_path already has MCP items; leaving it unchanged." >&2
        exit 1
    fi
    index=$(printf '%s\n' "$current" | sed -n 's/^ *"ModifyIndex": *\([0-9][0-9]*\).*/\1/p' | head -n 1)
    [ -n "$index" ] || { echo "Could not read the ModifyIndex of $app_path." >&2; exit 1; }
    # Insert the new items at the start of the Items object; -check-index refuses
    # the write if the variable changed in the meantime.
    # The new values reach awk through its environment, not its arguments.
    token=$(openssl rand -hex 32)
    hmac=$(openssl rand -hex 32)
    printf '%s\n' "$current" |
        MCP_TOKEN=$token MCP_HMAC=$hmac awk '
            !done && sub(/"Items": *\{/, "\"Items\": {\"mcp_internal_token\": \"" ENVIRON["MCP_TOKEN"] "\", \"mcp_upload_hmac_key\": \"" ENVIRON["MCP_HMAC"] "\",") { done = 1 }
            { print }
            END { if (!done) exit 1 }
        ' |
        nomad var put -in=json -out=none -check-index="$index" "$app_path" -
    if ! nomad var get -item=mcp_internal_token "$app_path" >/dev/null 2>&1; then
        echo "Could not add the MCP items to $app_path." >&2
        exit 1
    fi
    echo "Added mcp_internal_token and mcp_upload_hmac_key to $app_path."
    exit 0
fi

if exists "$app_path"; then
    echo "$app_path already exists; leaving it unchanged." >&2
    echo "Add or change items with: nomad var get -out=json $app_path, then nomad var put." >&2
    exit 1
fi
if $with_mysql && exists "$mysql_path"; then
    echo "$mysql_path already exists; leaving it unchanged." >&2
    exit 1
fi

# Hex and base64 values need no JSON escaping.
mysql_password=$(openssl rand -hex 32)

printf '{"Items":{"jwt_secret":"%s","secret_key":"%s","mysql_password":"%s","mcp_internal_token":"%s","mcp_upload_hmac_key":"%s"}}\n' \
    "$(openssl rand -hex 32)" "$(openssl rand -base64 32)" "$mysql_password" \
    "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" | put "$app_path"
echo "Created $app_path (jwt_secret, secret_key, mysql_password, mcp_internal_token, mcp_upload_hmac_key)."

if $with_mysql; then
    if ! printf '{"Items":{"mysql_password":"%s","mysql_root_password":"%s"}}\n' \
        "$mysql_password" "$(openssl rand -hex 32)" | put "$mysql_path"; then
        echo "Could not create $mysql_path. Remove $app_path (nomad var purge $app_path) before running this again." >&2
        exit 1
    fi
    echo "Created $mysql_path (mysql_password, mysql_root_password)."
else
    cat <<STEPS
Create the MySQL user with the generated password. To read it, run:
  nomad var get -item=mysql_password $app_path
STEPS
fi

cat <<STEPS
Back up these values: without secret_key, credentials saved in Administration
cannot be decrypted. Next, run the job (see docs/nomad.md) and find the first
admin token with:
  nomad alloc logs -task server <alloc-id> | grep -i "setup token"
STEPS
