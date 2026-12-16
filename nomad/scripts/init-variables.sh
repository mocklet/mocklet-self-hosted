#!/bin/sh
# Create the Nomad Variables that hold Mocklet's secrets.
#
# Usage: init-variables.sh [--with-mysql] [job-name]
#
#   job-name      Mocklet job name (default: mocklet). Secrets go to nomad/jobs/<job-name>.
#   --with-mysql  Also create nomad/jobs/<job-name>-mysql for the example MySQL job
#                 (mysql.nomad.hcl) with the same application password.
#
# Uses the nomad CLI's usual settings (NOMAD_ADDR, NOMAD_TOKEN, NOMAD_NAMESPACE).
# Secrets are passed on standard input, so they never appear in the process list,
# and are never printed. Existing variables are left untouched.
set -eu

with_mysql=false
job=mocklet
for arg in "$@"; do
    case "$arg" in
        --with-mysql) with_mysql=true ;;
        -h|--help)
            sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        -*)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
        *) job=$arg ;;
    esac
done

case "$job" in
    ''|*[!a-z0-9-]*)
        echo "Use a job name with lowercase letters, digits and dashes." >&2
        exit 2
        ;;
esac

command -v nomad >/dev/null || { echo "The nomad CLI is required." >&2; exit 1; }
command -v openssl >/dev/null || { echo "openssl is required." >&2; exit 1; }

app_path="nomad/jobs/$job"
mysql_path="nomad/jobs/$job-mysql"

exists() {
    nomad var get "$1" >/dev/null 2>&1
}

# put PATH: reads a JSON object of items on stdin. -check-index=0 refuses to
# overwrite a variable created in the meantime.
put() {
    nomad var put -in=json -out=none -check-index=0 "$1" -
}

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

printf '{"Items":{"jwt_secret":"%s","secret_key":"%s","mysql_password":"%s"}}\n' \
    "$(openssl rand -hex 32)" "$(openssl rand -base64 32)" "$mysql_password" | put "$app_path"
echo "Created $app_path (jwt_secret, secret_key, mysql_password)."

if $with_mysql; then
    printf '{"Items":{"mysql_password":"%s","mysql_root_password":"%s"}}\n' \
        "$mysql_password" "$(openssl rand -hex 32)" | put "$mysql_path"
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
