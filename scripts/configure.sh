#!/bin/bash
# Media Stack Auto-Configurator
# Run this ONCE after "docker compose up -d" to configure all services.
# Replaces manual Steps 8-10 from SETUP.md.
# Usage: bash scripts/configure.sh [--non-interactive] [--help]

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NON_INTERACTIVE=false

usage() {
    cat <<EOF
Usage: bash scripts/configure.sh [OPTIONS]

Options:
  --non-interactive   Skip interactive Seerr Plex login wiring
  --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --non-interactive)
            NON_INTERACTIVE=true
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

# Load .env
if [[ ! -f "$SCRIPT_DIR/.env" ]]; then
    echo -e "${RED}Error:${NC} .env file not found. Run setup.sh first."
    exit 1
fi
# shellcheck source=scripts/lib/download-client.sh
source "$SCRIPT_DIR/scripts/lib/download-client.sh"

DOWNLOAD_CLIENT="$(get_download_client "$SCRIPT_DIR/.env")"

# Usenet mode needs provider + indexer details. Ask for any that are missing.
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    missing_usenet="$(usenet_missing_settings "$SCRIPT_DIR/.env" | tr '\n' ' ')"
    if [[ -n "${missing_usenet// /}" ]]; then
        if [[ "$NON_INTERACTIVE" == true ]]; then
            echo -e "${RED}Error:${NC} Usenet mode is on but these .env values are empty: $missing_usenet"
            echo "  Fill them in (see SETUP.md), or run without --non-interactive to be asked."
            exit 1
        fi
        echo -e "${CYAN}Usenet details needed${NC}"
        prompt_usenet_details "$SCRIPT_DIR/.env"
        echo ""
    fi
fi

source "$SCRIPT_DIR/.env"

MEDIA_SERVER="${MEDIA_SERVER:-plex}"

# Permanent qBittorrent / SABnzbd web UI password (generated randomly)
QB_PASSWORD="media$(openssl rand -hex 12)"
SAB_PASSWORD="media$(openssl rand -hex 12)"
CREDS_FILE="$MEDIA_DIR/state/first-run-credentials.txt"
SAB_URL="http://localhost:8085"
SAB_KEY=""

# ============================================================
# Helper functions
# ============================================================

# Problems collected for the "Needs attention" summary at the end
ATTENTION=()

log() { echo -e "  ${GREEN}OK${NC}  $1"; }
warn() { echo -e "  ${YELLOW}..${NC}  $1"; }
fail() { echo -e "  ${RED}FAIL${NC}  $1"; ATTENTION+=("$1"); }
# A warning that also goes in the end summary
attention() { warn "$1"; ATTENTION+=("$1"); }

# Body for a Prowlarr Newznab (Usenet) indexer, from INDEXER_* in .env
newznab_indexer_json() {
    local name url
    name="$(json_escape "${INDEXER_NAME:-My Indexer}")"
    url="${INDEXER_URL%/}"
    url="${url%/api}"          # people often paste the full .../api address
    url="$(json_escape "$url")"
    cat <<EOF
{
    "name": "$name",
    "implementation": "Newznab",
    "configContract": "NewznabSettings",
    "protocol": "usenet",
    "enable": true,
    "redirect": true,
    "appProfileId": 1,
    "priority": 25,
    "fields": [
        {"name": "baseUrl", "value": "$url"},
        {"name": "apiPath", "value": "/api"},
        {"name": "apiKey", "value": "$(json_escape "$INDEXER_API_KEY")"},
        {"name": "additionalParameters", "value": ""}
    ],
    "tags": []
}
EOF
}

# Test the provider login through SABnzbd without saving anything.
# Sets USENET_TEST_MSG on failure.
test_usenet_provider() {
    local body
    USENET_TEST_MSG=""
    body="$(curl -sS --max-time 60 -G "$SAB_URL/api" \
        --data-urlencode "apikey=$SAB_KEY" --data-urlencode "output=json" \
        --data-urlencode "mode=config" --data-urlencode "name=test_server" \
        --data-urlencode "server=$USENET_HOST" \
        --data-urlencode "host=$USENET_HOST" --data-urlencode "port=${USENET_PORT:-563}" \
        --data-urlencode "ssl=${USENET_SSL:-1}" --data-urlencode "username=$USENET_USERNAME" \
        --data-urlencode "password=$USENET_PASSWORD" \
        --data-urlencode "connections=${USENET_CONNECTIONS:-20}" 2>/dev/null || true)"
    if grep -qE '"result": *true' <<<"$body"; then
        return 0
    fi
    USENET_TEST_MSG="$(sed -n 's/.*"message": *"\(.*\)"}}.*/\1/p' <<<"$body" | sed 's/\\"/"/g' | head -1)"
    USENET_TEST_MSG="${USENET_TEST_MSG:-SABnzbd gave no answer}"
    return 1
}

# Test the indexer URL + API key through Prowlarr without saving anything.
# Sets USENET_TEST_MSG on failure.
test_usenet_indexer() {
    local body_file http_code
    USENET_TEST_MSG=""
    body_file="$(mktemp)"
    http_code=$(curl -sS -o "$body_file" -w "%{http_code}" --max-time 60 \
        -H "Content-Type: application/json" -H "X-Api-Key: $PROWLARR_KEY" \
        -d "$(newznab_indexer_json)" "http://localhost:9696/api/v1/indexer/test" || echo "000")
    if [[ "$http_code" =~ ^2 ]]; then
        rm -f "$body_file"
        return 0
    fi
    USENET_TEST_MSG="$(sed -n 's/.*"errorMessage": *"\([^"]*\)".*/\1/p' "$body_file" | head -1)"
    USENET_TEST_MSG="${USENET_TEST_MSG:-Prowlarr could not reach the indexer (HTTP $http_code)}"
    rm -f "$body_file"
    return 1
}

save_credentials() {
    mkdir -p "$(dirname "$CREDS_FILE")"
    {
        echo "# Media Stack first-run credentials"
        echo "# Generated: $(date '+%Y-%m-%d %H:%M:%S')"
        if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
            echo "SABnzbd URL: $SAB_URL"
            echo "SABnzbd Username: admin"
            echo "SABnzbd Password: $SAB_PASSWORD"
            echo "SABnzbd API Key: $SAB_KEY"
        else
            echo "qBittorrent Username: admin"
            echo "qBittorrent Password: $QB_PASSWORD"
        fi
        echo "Radarr API Key: $RADARR_KEY"
        echo "Sonarr API Key: $SONARR_KEY"
        echo "Prowlarr API Key: $PROWLARR_KEY"
    } > "$CREDS_FILE"
    chmod 600 "$CREDS_FILE"
}

# Call the SABnzbd API. Usage: sab_api "label" mode=... key=value ...
# Values are URL-encoded, so passwords with symbols are safe.
sab_api() {
    local label="$1"
    shift
    local args=(-G "$SAB_URL/api" --data-urlencode "apikey=$SAB_KEY" --data-urlencode "output=json")
    local pair body

    for pair in "$@"; do
        args+=(--data-urlencode "$pair")
    done

    body="$(curl -sS --max-time 30 "${args[@]}" 2>&1 || true)"
    if [[ -z "$body" ]] || grep -qiE '"error"|"status": *false|Access denied|^curl:' <<<"$body"; then
        fail "$label"
        echo "    ${body:0:200}" >&2
        return 1
    fi
    log "$label"
}

get_sab_api_key() {
    local ini="$MEDIA_DIR/config/sabnzbd/sabnzbd.ini"
    local attempt=0 key

    while [[ $attempt -lt 30 ]]; do
        if [[ -f "$ini" ]]; then
            key="$(sed -n 's/^api_key *= *//p' "$ini" | head -1 | tr -d '[:space:]')"
            if [[ -n "$key" ]]; then
                echo "$key"
                return 0
            fi
        fi
        sleep 2
        ((attempt++))
    done
    fail "Could not read API key for sabnzbd (looked in $ini)"
    return 1
}

api_post_json() {
    local label="$1"
    local url="$2"
    local api_key="$3"
    local payload="$4"
    local body_file http_code

    body_file="$(mktemp)"
    http_code=$(curl -sS -o "$body_file" -w "%{http_code}" \
        -H "Content-Type: application/json" \
        -H "X-Api-Key: $api_key" \
        -d "$payload" "$url" || echo "000")

    if [[ "$http_code" =~ ^2 ]]; then
        log "$label"
        rm -f "$body_file"
        return 0
    fi

    if grep -qiE "already exists|already configured|must be unique|should be unique|duplicate" "$body_file"; then
        warn "$label (already configured)"
        rm -f "$body_file"
        return 0
    fi

    local detail
    detail="$(sed -n 's/.*"errorMessage": *"\([^"]*\)".*/\1/p' "$body_file" | sed "s/\\\\u0027/'/g" | head -1)"
    if [[ -z "$detail" ]]; then
        detail="$(head -c 160 "$body_file" | tr '\n' ' ')"
    fi
    fail "$label (HTTP $http_code)${detail:+: $detail}"
    rm -f "$body_file"
    # Keep going: the problem is listed in the summary at the end
    return 0
}

api_post_form() {
    local label="$1"
    local url="$2"
    local cookie="$3"
    shift 3

    if curl -fsS -b "$cookie" "$url" "$@" >/dev/null; then
        log "$label"
        return 0
    fi

    fail "$label"
    # Keep going: the problem is listed in the summary at the end
    return 0
}

wait_for_service() {
    local name="$1"
    local url="$2"
    local max_attempts="${3:-30}"
    local attempt=0

    warn "Waiting for $name..."
    while [[ $attempt -lt $max_attempts ]]; do
        status=$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "$url" 2>/dev/null || true)
        if [[ "$status" =~ ^(200|301|302|303|307|308|401|403)$ ]]; then
            log "$name is ready"
            return 0
        fi
        sleep 2
        ((attempt++))
    done
    fail "$name didn't start after $((max_attempts * 2)) seconds"
    return 1
}

get_api_key() {
    local service="$1"
    local config_path="$MEDIA_DIR/config/$service/config.xml"
    local max_attempts=30
    local attempt=0

    while [[ $attempt -lt $max_attempts ]]; do
        if [[ -f "$config_path" ]]; then
            local key=$(grep -o '<ApiKey>[^<]*</ApiKey>' "$config_path" 2>/dev/null | sed 's/<[^>]*>//g')
            if [[ -n "$key" ]]; then
                echo "$key"
                return 0
            fi
        fi
        sleep 2
        ((attempt++))
    done
    fail "Could not read API key for $service"
    return 1
}

# ============================================================
# Start
# ============================================================

echo ""
echo "=============================="
echo "  Media Stack Configurator"
echo "=============================="
echo ""
echo "This will auto-configure all services. Takes about 2 minutes."
echo ""

# ============================================================
# 1. Wait for all services to be ready
# ============================================================

echo -e "${CYAN}[1/6] Waiting for services to start...${NC}"
echo ""

if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    wait_for_service "SABnzbd" "$SAB_URL/api?mode=version"
else
    wait_for_service "qBittorrent" "http://localhost:8080"
fi
wait_for_service "Prowlarr" "http://localhost:9696"
wait_for_service "Radarr" "http://localhost:7878"
wait_for_service "Sonarr" "http://localhost:8989"
wait_for_service "Bazarr" "http://localhost:6767"
wait_for_service "FlareSolverr" "http://localhost:8191"
wait_for_service "Seerr" "http://localhost:5055"

echo ""

# ============================================================
# 2. Extract API keys
# ============================================================

echo -e "${CYAN}[2/6] Reading API keys...${NC}"
echo ""

RADARR_KEY=$(get_api_key "radarr")
log "Radarr API key: ${RADARR_KEY:0:8}..."

SONARR_KEY=$(get_api_key "sonarr")
log "Sonarr API key: ${SONARR_KEY:0:8}..."

PROWLARR_KEY=$(get_api_key "prowlarr")
log "Prowlarr API key: ${PROWLARR_KEY:0:8}..."

if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    SAB_KEY=$(get_sab_api_key)
    log "SABnzbd API key: ${SAB_KEY:0:8}..."
fi

echo ""

# ============================================================
# 2b. Usenet mode: test provider login + indexer key BEFORE changing anything
# ============================================================

# Ask whether to re-enter details after a failed test. Exits when the
# answer is no, or straight away in --non-interactive mode.
retry_or_exit() {
    local what="$1"
    local env_keys="$2"
    local answer

    if [[ "$NON_INTERACTIVE" == true ]]; then
        echo ""
        echo -e "  ${RED}Stopped:${NC} nothing has been changed yet."
        echo "  Fix $env_keys in .env, then run: bash scripts/configure.sh"
        exit 1
    fi
    echo ""
    _ask answer "Re-enter your $what details? (Y/n)" "Y"
    if [[ "$answer" =~ ^[Nn] ]]; then
        echo ""
        echo -e "  ${RED}Stopped:${NC} nothing has been changed yet."
        echo "  Fix $env_keys in .env, then run: bash scripts/configure.sh"
        exit 1
    fi
    echo ""
}

if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    echo -e "${CYAN}Checking your Usenet details...${NC}"
    echo ""

    until test_usenet_provider; do
        echo -e "  ${RED}FAIL${NC}  Usenet provider login: $USENET_TEST_MSG"
        retry_or_exit "provider" "USENET_HOST / USENET_PORT / USENET_USERNAME / USENET_PASSWORD"
        prompt_usenet_provider "$SCRIPT_DIR/.env"
        source "$SCRIPT_DIR/.env"
        echo ""
    done
    log "Usenet provider login works ($USENET_HOST)"

    until test_usenet_indexer; do
        echo -e "  ${RED}FAIL${NC}  Usenet indexer: $USENET_TEST_MSG"
        retry_or_exit "indexer" "INDEXER_URL / INDEXER_API_KEY"
        prompt_usenet_indexer "$SCRIPT_DIR/.env"
        source "$SCRIPT_DIR/.env"
        echo ""
    done
    log "Usenet indexer API key works (${INDEXER_NAME:-My Indexer})"
    echo ""
fi

# ============================================================
# 3. Configure qBittorrent
# ============================================================

configure_qbittorrent() {
echo -e "${CYAN}[3/6] Configuring qBittorrent...${NC}"
echo ""

# Get temporary password from logs
QB_TEMP_PASS=$(docker logs qbittorrent 2>&1 | grep -o 'temporary password is provided for this session: [^ ]*' | tail -1 | awk '{print $NF}')

if [[ -z "$QB_TEMP_PASS" ]]; then
    # Try the older log format
    QB_TEMP_PASS=$(docker logs qbittorrent 2>&1 | sed -n 's/.*password: \([^[:space:]]*\).*/\1/p' | tail -1)
fi

if [[ -z "$QB_TEMP_PASS" ]]; then
    warn "Could not find temp password. qBit may already be configured."
    # Try default admin/adminadmin
    QB_TEMP_PASS="adminadmin"
fi

# Authenticate with qBittorrent
QB_COOKIE=$(curl -s -c - "http://localhost:8080/api/v2/auth/login" \
    --data-urlencode "username=admin" \
    --data-urlencode "password=$QB_TEMP_PASS" 2>/dev/null | grep SID | awk '{print $NF}')

if [[ -z "$QB_COOKIE" ]]; then
    fail "Could not authenticate with qBittorrent"
    echo "  You may need to configure it manually at http://localhost:8080"
else
    # Set permanent password + all preferences in one call
    api_post_form "Password set and preferences configured" "http://localhost:8080/api/v2/app/setPreferences" "SID=$QB_COOKIE" \
        --data-urlencode "json={
            \"web_ui_password\": \"$QB_PASSWORD\",
            \"max_ratio\": 0,
            \"max_seeding_time\": 0,
            \"max_ratio_act\": 0,
            \"up_limit\": 1024,
            \"save_path\": \"/downloads/complete\",
            \"temp_path_enabled\": true,
            \"temp_path\": \"/downloads/incomplete\",
            \"preallocate_all\": false,
            \"add_trackers_enabled\": false
        }"

    # Create download categories
    api_post_form "Download category created: radarr" "http://localhost:8080/api/v2/torrents/createCategory" "SID=$QB_COOKIE" \
        --data-urlencode "category=radarr" \
        --data-urlencode "savePath=/downloads/complete/radarr"
    api_post_form "Download category created: tv-sonarr" "http://localhost:8080/api/v2/torrents/createCategory" "SID=$QB_COOKIE" \
        --data-urlencode "category=tv-sonarr" \
        --data-urlencode "savePath=/downloads/complete/tv-sonarr"
fi
}

configure_sabnzbd() {
    echo -e "${CYAN}[3/6] Configuring SABnzbd (Usenet)...${NC}"
    echo ""

    local whitelist
    whitelist="$(sed -n 's/^host_whitelist *= *//p' "$MEDIA_DIR/config/sabnzbd/sabnzbd.ini" 2>/dev/null | head -1)"
    # Radarr/Sonarr reach SABnzbd by its container name, which SABnzbd must trust
    if [[ ",${whitelist// /}," != *",sabnzbd,"* ]]; then
        whitelist="${whitelist:+$whitelist, }sabnzbd"
    fi

    sab_api "Hostname 'sabnzbd' trusted for Radarr/Sonarr" \
        "mode=set_config" "section=misc" "keyword=host_whitelist" "value=$whitelist" || true
    sab_api "Download folders set (/downloads/incomplete -> /downloads/complete)" \
        "mode=set_config" "section=misc" "keyword=download_dir" "value=/downloads/incomplete" || true
    sab_api "Completed folder set" \
        "mode=set_config" "section=misc" "keyword=complete_dir" "value=/downloads/complete" || true
    sab_api "Web UI login set" \
        "mode=set_config" "section=misc" "keyword=username" "value=admin" || true
    sab_api "Web UI password set" \
        "mode=set_config" "section=misc" "keyword=password" "value=$SAB_PASSWORD" || true

    # Categories that Radarr/Sonarr tag downloads with
    sab_api "Download category ready: movies" \
        "mode=set_config" "section=categories" "name=movies" "dir=movies" || true
    sab_api "Download category ready: tv" \
        "mode=set_config" "section=categories" "name=tv" "dir=tv" || true

    # Usenet provider (news server). Re-running updates the same entry.
    local ssl="${USENET_SSL:-1}"
    sab_api "Usenet server added: $USENET_HOST" \
        "mode=set_config" "section=servers" "name=$USENET_HOST" \
        "host=$USENET_HOST" "port=${USENET_PORT:-563}" "ssl=$ssl" \
        "username=$USENET_USERNAME" "password=$USENET_PASSWORD" \
        "connections=${USENET_CONNECTIONS:-20}" "enable=1" || true
}

if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    configure_sabnzbd
else
    configure_qbittorrent
fi

save_credentials

echo ""

# ============================================================
# 4. Configure Radarr & Sonarr
# ============================================================

echo -e "${CYAN}[4/6] Configuring Radarr & Sonarr...${NC}"
echo ""

# --- Radarr: Add root folder ---
api_post_json "Radarr root folder set to /movies" \
    "http://localhost:7878/api/v3/rootfolder" \
    "$RADARR_KEY" \
    '{"path": "/movies", "accessible": true}'

# --- Radarr: Add download client ---
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
api_post_json "Radarr download client configured (SABnzbd)" \
    "http://localhost:7878/api/v3/downloadclient" \
    "$RADARR_KEY" \
    "{
        \"enable\": true,
        \"protocol\": \"usenet\",
        \"priority\": 1,
        \"name\": \"SABnzbd\",
        \"implementation\": \"Sabnzbd\",
        \"configContract\": \"SabnzbdSettings\",
        \"fields\": [
            {\"name\": \"host\", \"value\": \"sabnzbd\"},
            {\"name\": \"port\", \"value\": 8080},
            {\"name\": \"useSsl\", \"value\": false},
            {\"name\": \"urlBase\", \"value\": \"\"},
            {\"name\": \"apiKey\", \"value\": \"$SAB_KEY\"},
            {\"name\": \"movieCategory\", \"value\": \"movies\"},
            {\"name\": \"recentMoviePriority\", \"value\": -100},
            {\"name\": \"olderMoviePriority\", \"value\": -100}
        ],
        \"removeCompletedDownloads\": true,
        \"removeFailedDownloads\": true,
        \"tags\": []
    }" || true
else
api_post_json "Radarr download client configured" \
    "http://localhost:7878/api/v3/downloadclient" \
    "$RADARR_KEY" \
    "{
        \"enable\": true,
        \"protocol\": \"torrent\",
        \"name\": \"qBittorrent\",
        \"implementation\": \"QBittorrent\",
        \"configContract\": \"QBittorrentSettings\",
        \"fields\": [
            {\"name\": \"host\", \"value\": \"gluetun\"},
            {\"name\": \"port\", \"value\": 8080},
            {\"name\": \"username\", \"value\": \"admin\"},
            {\"name\": \"password\", \"value\": \"$QB_PASSWORD\"},
            {\"name\": \"movieCategory\", \"value\": \"radarr\"},
            {\"name\": \"recentMoviePriority\", \"value\": 0},
            {\"name\": \"olderMoviePriority\", \"value\": 0},
            {\"name\": \"initialState\", \"value\": 0},
            {\"name\": \"sequentialOrder\", \"value\": false},
            {\"name\": \"firstAndLast\", \"value\": false}
        ],
        \"removeCompletedDownloads\": true,
        \"removeFailedDownloads\": true
    }"
fi

# --- Sonarr: Add root folder ---
api_post_json "Sonarr root folder set to /tv" \
    "http://localhost:8989/api/v3/rootfolder" \
    "$SONARR_KEY" \
    '{"path": "/tv", "accessible": true}'

# --- Sonarr: Add download client ---
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
api_post_json "Sonarr download client configured (SABnzbd)" \
    "http://localhost:8989/api/v3/downloadclient" \
    "$SONARR_KEY" \
    "{
        \"enable\": true,
        \"protocol\": \"usenet\",
        \"priority\": 1,
        \"name\": \"SABnzbd\",
        \"implementation\": \"Sabnzbd\",
        \"configContract\": \"SabnzbdSettings\",
        \"fields\": [
            {\"name\": \"host\", \"value\": \"sabnzbd\"},
            {\"name\": \"port\", \"value\": 8080},
            {\"name\": \"useSsl\", \"value\": false},
            {\"name\": \"urlBase\", \"value\": \"\"},
            {\"name\": \"apiKey\", \"value\": \"$SAB_KEY\"},
            {\"name\": \"tvCategory\", \"value\": \"tv\"},
            {\"name\": \"recentTvPriority\", \"value\": -100},
            {\"name\": \"olderTvPriority\", \"value\": -100}
        ],
        \"removeCompletedDownloads\": true,
        \"removeFailedDownloads\": true,
        \"tags\": []
    }" || true
else
api_post_json "Sonarr download client configured" \
    "http://localhost:8989/api/v3/downloadclient" \
    "$SONARR_KEY" \
    "{
        \"enable\": true,
        \"protocol\": \"torrent\",
        \"name\": \"qBittorrent\",
        \"implementation\": \"QBittorrent\",
        \"configContract\": \"QBittorrentSettings\",
        \"fields\": [
            {\"name\": \"host\", \"value\": \"gluetun\"},
            {\"name\": \"port\", \"value\": 8080},
            {\"name\": \"username\", \"value\": \"admin\"},
            {\"name\": \"password\", \"value\": \"$QB_PASSWORD\"},
            {\"name\": \"tvCategory\", \"value\": \"tv-sonarr\"},
            {\"name\": \"recentTvPriority\", \"value\": 0},
            {\"name\": \"olderTvPriority\", \"value\": 0},
            {\"name\": \"initialState\", \"value\": 0},
            {\"name\": \"sequentialOrder\", \"value\": false},
            {\"name\": \"firstAndLast\", \"value\": false}
        ],
        \"removeCompletedDownloads\": true,
        \"removeFailedDownloads\": true
    }"
fi

echo ""

# ============================================================
# 5. Configure Prowlarr
# ============================================================

echo -e "${CYAN}[5/6] Configuring Prowlarr...${NC}"
echo ""

# --- Create FlareSolverr tag (ID will be 1) ---
FLARE_TAG_ID=$(curl -fsS "http://localhost:9696/api/v1/tag" \
    -H "X-Api-Key: $PROWLARR_KEY" \
    -H "Content-Type: application/json" \
    -d '{"label": "flaresolverr"}' | grep -o '"id":[0-9]*' | head -1 | cut -d: -f2)
FLARE_TAG_ID="${FLARE_TAG_ID:-1}"
log "FlareSolverr tag created (ID: $FLARE_TAG_ID)"

# --- Add FlareSolverr indexer proxy ---
api_post_json "FlareSolverr proxy added" \
    "http://localhost:9696/api/v1/indexerProxy" \
    "$PROWLARR_KEY" \
    "{
        \"name\": \"FlareSolverr\",
        \"implementation\": \"FlareSolverr\",
        \"configContract\": \"FlareSolverrSettings\",
        \"fields\": [
            {\"name\": \"host\", \"value\": \"http://flaresolverr:8191\"},
            {\"name\": \"requestTimeout\", \"value\": 60}
        ],
        \"tags\": [$FLARE_TAG_ID]
    }"

# --- Add indexers ---

# Helper to add a Prowlarr indexer
add_indexer() {
    local name="$1"
    local implementation="$2"
    local base_url="$3"
    local tags="$4"

    api_post_json "Indexer added: $name" \
        "http://localhost:9696/api/v1/indexer" \
        "$PROWLARR_KEY" \
        "{
            \"name\": \"$name\",
            \"implementation\": \"$implementation\",
            \"configContract\": \"${implementation}Settings\",
            \"protocol\": \"torrent\",
            \"enable\": true,
            \"appProfileId\": 1,
            \"fields\": [
                {\"name\": \"baseUrl\", \"value\": \"$base_url\"},
                {\"name\": \"sortRequestLimit\", \"value\": 100},
                {\"name\": \"multiLanguages\", \"value\": []}
            ],
            \"tags\": [$tags]
        }"
}

# Cardigann-based indexers use a different format
add_cardigann_indexer() {
    local name="$1"
    local definition_name="$2"
    local base_url="$3"
    local tags="$4"

    api_post_json "Indexer added: $name" \
        "http://localhost:9696/api/v1/indexer" \
        "$PROWLARR_KEY" \
        "{
            \"name\": \"$name\",
            \"definitionName\": \"$definition_name\",
            \"implementation\": \"Cardigann\",
            \"configContract\": \"CardigannSettings\",
            \"protocol\": \"torrent\",
            \"enable\": true,
            \"appProfileId\": 1,
            \"fields\": [
                {\"name\": \"baseUrl\", \"value\": \"$base_url\"},
                {\"name\": \"sortRequestLimit\", \"value\": 100},
                {\"name\": \"multiLanguages\", \"value\": []}
            ],
            \"tags\": [$tags]
        }"
}

# Usenet indexer (any Newznab-compatible site: NZBgeek, DrunkenSlug, NZBFinder, ...)
add_newznab_indexer() {
    api_post_json "Usenet indexer added: ${INDEXER_NAME:-My Indexer}" \
        "http://localhost:9696/api/v1/indexer" \
        "$PROWLARR_KEY" \
        "$(newznab_indexer_json)"
}

if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    add_newznab_indexer || true
else
    add_cardigann_indexer "YTS" "yts" "https://yts.mx" ""
    add_cardigann_indexer "1337x" "1337x" "https://1337x.to" "$FLARE_TAG_ID"
    add_cardigann_indexer "EZTV" "eztv" "https://eztvx.to" ""
    add_cardigann_indexer "TorrentGalaxy" "torrentgalaxy" "https://torrentgalaxy.to" ""
fi

# --- Connect Radarr as app ---
api_post_json "Prowlarr connected to Radarr" \
    "http://localhost:9696/api/v1/applications" \
    "$PROWLARR_KEY" \
    "{
        \"name\": \"Radarr\",
        \"implementation\": \"Radarr\",
        \"configContract\": \"RadarrSettings\",
        \"syncLevel\": \"fullSync\",
        \"fields\": [
            {\"name\": \"prowlarrUrl\", \"value\": \"http://prowlarr:9696\"},
            {\"name\": \"baseUrl\", \"value\": \"http://radarr:7878\"},
            {\"name\": \"apiKey\", \"value\": \"$RADARR_KEY\"},
            {\"name\": \"syncCategories\", \"value\": [2000, 2010, 2020, 2030, 2040, 2045, 2050, 2060, 2070, 2080]}
        ],
        \"tags\": []
    }"

# --- Connect Sonarr as app ---
api_post_json "Prowlarr connected to Sonarr" \
    "http://localhost:9696/api/v1/applications" \
    "$PROWLARR_KEY" \
    "{
        \"name\": \"Sonarr\",
        \"implementation\": \"Sonarr\",
        \"configContract\": \"SonarrSettings\",
        \"syncLevel\": \"fullSync\",
        \"fields\": [
            {\"name\": \"prowlarrUrl\", \"value\": \"http://prowlarr:9696\"},
            {\"name\": \"baseUrl\", \"value\": \"http://sonarr:8989\"},
            {\"name\": \"apiKey\", \"value\": \"$SONARR_KEY\"},
            {\"name\": \"syncCategories\", \"value\": [5000, 5010, 5020, 5030, 5040, 5045, 5050, 5060, 5070, 5080]}
        ],
        \"tags\": []
    }"

# --- Trigger Prowlarr to sync indexers to apps ---
api_post_json "Indexer sync triggered" \
    "http://localhost:9696/api/v1/command" \
    "$PROWLARR_KEY" \
    '{"name": "ApplicationIndexerSync"}'

echo ""

# ============================================================
# 6. Configure Seerr
# ============================================================

echo -e "${CYAN}[6/6] Configuring Seerr...${NC}"
echo ""
if [[ "$NON_INTERACTIVE" == true ]]; then
    if [[ "$MEDIA_SERVER" == "jellyfin" ]]; then
        warn "Non-interactive mode: skipping Seerr Jellyfin sign-in prompt."
        warn "Manually open http://localhost:5055, select \"Use your Jellyfin account\","
        warn "and enter http://jellyfin:8096 as the Jellyfin URL. Then run this script again"
        warn "to connect Seerr to Radarr/Sonarr."
    else
        warn "Non-interactive mode: skipping Seerr Plex sign-in prompt."
        warn "Open http://localhost:5055 and sign in with Plex, then run this script again"
        warn "to connect Seerr to Radarr/Sonarr."
    fi
elif [[ "$MEDIA_SERVER" == "jellyfin" ]]; then
    echo -e "  ${YELLOW}ACTION NEEDED:${NC} Open ${CYAN}http://localhost:5055${NC} in your browser"
    echo "  1. Click \"Use your Jellyfin account\""
    echo "  2. Enter Jellyfin URL: ${CYAN}http://jellyfin:8096${NC}"
    echo "  3. Enter your Jellyfin username and password"
    echo ""
    read -p "  Press Enter after you've signed in to Seerr..."
    echo ""
    sleep 3
else
    echo -e "  ${YELLOW}ACTION NEEDED:${NC} Open ${CYAN}http://localhost:5055${NC} in your browser"
    echo "  and click \"Sign In With Plex\". Log in with your Plex account."
    echo ""
    read -p "  Press Enter after you've signed in to Seerr..."
    echo ""

    # Wait a moment for Seerr to process the login
    sleep 3
fi

# Seerr writes its API key to settings.json on first start. The key only
# works once someone has signed in (that first user becomes the admin).
SEERR_SETTINGS="$MEDIA_DIR/config/seerr/settings.json"
SEERR_KEY="$(plutil -extract main.apiKey raw -o - "$SEERR_SETTINGS" 2>/dev/null || true)"

seerr_signed_in() {
    [[ -n "$SEERR_KEY" ]] || return 1
    [[ "$(curl -s -o /dev/null -w "%{http_code}" -H "X-Api-Key: $SEERR_KEY" \
        "http://localhost:5055/api/v1/settings/radarr" 2>/dev/null)" == "200" ]]
}

if [[ "$NON_INTERACTIVE" != true ]]; then
    until seerr_signed_in; do
        echo -e "  ${YELLOW}Seerr doesn't show a signed-in admin yet.${NC}"
        read -r -p "  Finish signing in at http://localhost:5055, then press Enter (or type s to skip): " seerr_answer
        if [[ "$seerr_answer" =~ ^[Ss] ]]; then
            break
        fi
        sleep 2
    done
fi

# First quality profile from Radarr/Sonarr (Seerr needs its id and name).
# plutil ships with macOS and can read JSON.
first_profile() {
    local url="$1"
    local key="$2"
    local field="$3"
    local tmp value
    tmp="$(mktemp)"
    curl -fsS -H "X-Api-Key: $key" "$url" -o "$tmp" 2>/dev/null || true
    value="$(plutil -extract "0.$field" raw -o - "$tmp" 2>/dev/null || true)"
    rm -f "$tmp"
    printf '%s' "$value"
}

# Add a Radarr/Sonarr server to Seerr unless one with that hostname exists
seerr_add_service() {
    local label="$1"
    local service="$2"
    local payload="$3"

    if curl -s -H "X-Api-Key: $SEERR_KEY" "http://localhost:5055/api/v1/settings/$service" 2>/dev/null \
        | grep -q "\"hostname\": *\"$service\""; then
        warn "$label (already configured)"
        return 0
    fi
    api_post_json "$label" "http://localhost:5055/api/v1/settings/$service" "$SEERR_KEY" "$payload"
}

if ! seerr_signed_in; then
    attention "Seerr is not connected to Radarr/Sonarr yet: sign in at http://localhost:5055, then run this script again"
else
    RADARR_PROFILE_ID="$(first_profile "http://localhost:7878/api/v3/qualityprofile" "$RADARR_KEY" id)"
    RADARR_PROFILE_NAME="$(first_profile "http://localhost:7878/api/v3/qualityprofile" "$RADARR_KEY" name)"
    SONARR_PROFILE_ID="$(first_profile "http://localhost:8989/api/v3/qualityprofile" "$SONARR_KEY" id)"
    SONARR_PROFILE_NAME="$(first_profile "http://localhost:8989/api/v3/qualityprofile" "$SONARR_KEY" name)"
    RADARR_PROFILE_ID="${RADARR_PROFILE_ID:-1}"
    RADARR_PROFILE_NAME="$(json_escape "${RADARR_PROFILE_NAME:-Any}")"
    SONARR_PROFILE_ID="${SONARR_PROFILE_ID:-1}"
    SONARR_PROFILE_NAME="$(json_escape "${SONARR_PROFILE_NAME:-Any}")"

    seerr_add_service "Seerr connected to Radarr" radarr "{
        \"name\": \"Radarr\",
        \"hostname\": \"radarr\",
        \"port\": 7878,
        \"apiKey\": \"$RADARR_KEY\",
        \"useSsl\": false,
        \"activeProfileId\": $RADARR_PROFILE_ID,
        \"activeProfileName\": \"$RADARR_PROFILE_NAME\",
        \"activeDirectory\": \"/movies\",
        \"is4k\": false,
        \"minimumAvailability\": \"released\",
        \"isDefault\": true,
        \"externalUrl\": \"http://localhost:7878\"
    }"

    seerr_add_service "Seerr connected to Sonarr" sonarr "{
        \"name\": \"Sonarr\",
        \"hostname\": \"sonarr\",
        \"port\": 8989,
        \"apiKey\": \"$SONARR_KEY\",
        \"useSsl\": false,
        \"activeProfileId\": $SONARR_PROFILE_ID,
        \"activeProfileName\": \"$SONARR_PROFILE_NAME\",
        \"activeDirectory\": \"/tv\",
        \"activeAnimeProfileId\": $SONARR_PROFILE_ID,
        \"activeAnimeProfileName\": \"$SONARR_PROFILE_NAME\",
        \"activeAnimeDirectory\": \"/tv\",
        \"is4k\": false,
        \"enableSeasonFolders\": true,
        \"isDefault\": true,
        \"externalUrl\": \"http://localhost:8989\"
    }"
fi

echo ""

# ============================================================
# Done!
# ============================================================

if [[ ${#ATTENTION[@]} -gt 0 ]]; then
    echo "=============================="
    echo -e "  ${YELLOW}Configuration finished, but ${#ATTENTION[@]} item(s) need attention${NC}"
    echo "=============================="
    echo ""
    for item in "${ATTENTION[@]}"; do
        echo -e "  ${RED}*${NC} $item"
    done
    echo ""
    echo "  Fix these, then run: bash scripts/configure.sh"
    echo "  (It is safe to run again; finished steps are skipped.)"
    echo ""
else
    echo "=============================="
    echo -e "  ${GREEN}Configuration complete!${NC}"
    echo "=============================="
    echo ""
fi
echo "Your services:"
echo ""
echo "  Seerr (browse & request):  http://localhost:5055"
if [[ "$MEDIA_SERVER" == "jellyfin" ]]; then
    echo "  Jellyfin (watch):          http://localhost:8096"
else
    echo "  Plex (watch):              http://localhost:32400/web"
fi
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    echo "  SABnzbd (downloads):       $SAB_URL"
    echo "    Username: admin"
    echo "    Password: $SAB_PASSWORD"
else
    echo "  qBittorrent (downloads):   http://localhost:8080"
    echo "    Username: admin"
    echo "    Password: $QB_PASSWORD"
fi
echo ""
echo "  Radarr (movie admin):      http://localhost:7878"
echo "  Sonarr (TV admin):         http://localhost:8989"
echo "  Prowlarr (indexer admin):  http://localhost:9696"
echo "  Bazarr (subtitles):        http://localhost:6767"
echo ""
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    echo -e "  ${YELLOW}Save your SABnzbd password:${NC} $SAB_PASSWORD"
else
    echo -e "  ${YELLOW}Save your qBittorrent password:${NC} $QB_PASSWORD"
fi
echo "  Saved credentials:         $CREDS_FILE"
echo ""
echo "To request a movie or show, open Seerr and search for it."
echo "Everything else is automatic."
echo ""

if [[ ${#ATTENTION[@]} -gt 0 ]]; then
    exit 1
fi
