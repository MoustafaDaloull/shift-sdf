#!/usr/bin/env bash
# =============================================================================
# {{PROJECT_NAME}} — production env preflight (Shift SDF 0.2.5)
# -----------------------------------------------------------------------------
#   bash docker/prod-preflight.sh [ENV_FILE]      (default: .env.production)
#   make prod-preflight                           (same; run by prod-build/up)
#
# WHY THIS EXISTS
# compose.prod.yaml guards every secret with `${VAR:?}`. A guard only checks
# that a value is PRESENT — and the development `.env` copied from
# .env.example makes every one present: the published dummy APP_KEY,
# `change_me_*` passwords, `REDIS_HOST=redis`, `MAIL_HOST=mailpit`. A production
# build or smoke run fed that file passed every guard with values that protect
# nothing. This script refuses those values by CONTENT, before Compose runs.
#
# Precedence matches Compose: a non-empty variable in the shell environment
# wins over the file (that is how a platform injects secrets). Values are never
# printed — only the names of the keys that fail.
# =============================================================================
set -uo pipefail

ENV_FILE="${1:-.env.production}"
TEMPLATE=".env.example"
PROBLEMS=()

red()   { printf '\033[31m%s\033[0m\n' "$1"; }
green() { printf '\033[32m%s\033[0m\n' "$1"; }

if [ ! -f "$ENV_FILE" ]; then
    red "prod-preflight: $ENV_FILE not found."
    echo "  Production values come from an explicit file (PROD_ENV_FILE), never"
    echo "  from the development .env. Create it from the secret manager; it is"
    echo "  never committed (scripts/secret-scan.sh refuses .env.production)."
    exit 1
fi

# Reads KEY's value from a dotenv file: last assignment wins, surrounding
# quotes and a trailing CR (a file saved on Windows) are stripped.
file_value() {
    local key="$1" file="$2" line
    line="$(grep -E "^[[:space:]]*(export[[:space:]]+)?${key}=" "$file" 2>/dev/null | tail -n1)" || true
    line="${line#*=}"
    line="${line%$'\r'}"
    case "$line" in
        \"*\") line="${line#\"}"; line="${line%\"}" ;;
        \'*\') line="${line#\'}"; line="${line%\'}" ;;
    esac
    printf '%s' "$line"
}

# Effective value: the shell environment first, then the file.
value_of() {
    local key="$1"
    if [ -n "${!key:-}" ]; then printf '%s' "${!key}"; else file_value "$key" "$ENV_FILE"; fi
}

problem() { PROBLEMS+=("$1"); }

# ── 1. Required keys ─────────────────────────────────────────────────────────
REQUIRED="APP_KEY APP_URL DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD \
REDIS_HOST REDIS_PASSWORD REDIS_CACHE_HOST REDIS_CACHE_PASSWORD \
MAIL_HOST MAIL_PORT CSP_API_ORIGIN VITE_API_BASE_URL"
for key in $REQUIRED; do
    [ -n "$(value_of "$key")" ] || problem "$key is empty or missing"
done

# ── 2. The published template key ────────────────────────────────────────────
# Compared with the template's own value (read, not copied here, so the two
# cannot drift). As a fallback when the template is gone, the key is decoded:
# the shipped dummy decodes to the text "dummy-key-for-local-dev-only-…".
[ -f "$TEMPLATE" ] && TEMPLATE_KEY_FILE="$(file_value APP_KEY "$TEMPLATE")" || TEMPLATE_KEY_FILE=""
APP_KEY_VALUE="$(value_of APP_KEY)"
APP_KEY_DECODED="$(printf '%s' "${APP_KEY_VALUE#base64:}" | base64 -d 2>/dev/null | tr -d '\0' || true)"
if [ -n "$APP_KEY_VALUE" ] && { [ "$APP_KEY_VALUE" = "$TEMPLATE_KEY_FILE" ] \
        || [[ "$APP_KEY_DECODED" == dummy-key* ]]; }; then
    problem "APP_KEY is the public dummy key from .env.example"
fi

# ── 3. Template / example values anywhere ────────────────────────────────────
# Every key assigned in the file plus the required ones, so a shell-injected
# value is checked too.
KEYS="$(grep -E '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$ENV_FILE" \
    | sed -E 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/' | sort -u)"
for key in $(printf '%s\n%s\n' "$KEYS" "$REQUIRED" | tr ' ' '\n' | sort -u); do
    v="$(value_of "$key")"
    [ -z "$v" ] && continue
    lower="$(printf '%s' "$v" | tr '[:upper:]' '[:lower:]')"
    case "$lower" in
        *change_me*)                  problem "$key still holds a change_me template value" ;;
        *'{{'*'}}'*)                  problem "$key still holds a {{placeholder}}" ;;
        *example.com*|*example.org*|*example.net*|*.example|*.example/*|*.example:*)
                                      problem "$key points at an example domain" ;;
    esac
done

# ── 4. Development hosts ─────────────────────────────────────────────────────
# Compose service names of the development stack. 127.0.0.1 stays legal: an
# auth-proxy sidecar is a documented production shape (compose.prod.yaml).
for key in DB_HOST REDIS_HOST REDIS_CACHE_HOST MAIL_HOST; do
    case "$(value_of "$key")" in
        mysql|redis|redis-cache|mailpit)
            problem "$key names a development-stack container, not a managed service" ;;
    esac
done

# ── 5. The two Redis instances must be two ───────────────────────────────────
if [ -n "$(value_of REDIS_HOST)" ] \
   && [ "$(value_of REDIS_HOST):$(value_of REDIS_PORT)" = "$(value_of REDIS_CACHE_HOST):$(value_of REDIS_CACHE_PORT)" ]; then
    problem "REDIS_HOST and REDIS_CACHE_HOST are the same instance (see compose.prod.yaml)"
fi

if [ "${#PROBLEMS[@]}" -gt 0 ]; then
    red "prod-preflight: $ENV_FILE is not a production environment (${#PROBLEMS[@]} problem(s)):"
    for p in "${PROBLEMS[@]}"; do echo "  ✗ $p"; done
    exit 1
fi
green "prod-preflight: $ENV_FILE — OK"
