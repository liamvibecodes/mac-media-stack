#!/bin/bash
# Shared helpers for choosing the download method (torrent vs Usenet)
# and for reading/writing values in .env safely.
#
# DOWNLOAD_CLIENT=qbittorrent (default): qBittorrent + Gluetun VPN
# DOWNLOAD_CLIENT=sabnzbd:               SABnzbd (Usenet), no VPN container
#
# Usenet mode is switched on by layering docker-compose.usenet.yml on top of
# docker-compose.yml through COMPOSE_FILE in .env. The base compose file is
# never edited, so torrent users are unaffected.

USENET_COMPOSE_FILE_VALUE="docker-compose.yml:docker-compose.usenet.yml"

# Read KEY from an env file. Strips surrounding single or double quotes.
env_get() {
    local key="$1"
    local file="$2"
    local value

    [[ -f "$file" ]] || return 0
    value="$(sed -n "s/^${key}=//p" "$file" | tail -1)"
    if [[ "$value" == \'*\' ]]; then
        value="${value#\'}"
        value="${value%\'}"
    elif [[ "$value" == \"*\" ]]; then
        value="${value#\"}"
        value="${value%\"}"
    fi
    printf '%s\n' "$value"
}

# Write KEY=VALUE to an env file, replacing an existing line in place or
# appending a new one. Values with special characters are single-quoted so
# both `source .env` and docker compose read them literally.
env_set() {
    local key="$1"
    local value="$2"
    local file="$3"
    local line tmp

    if [[ "$value" =~ ^[A-Za-z0-9_./:@,+-]*$ ]]; then
        line="${key}=${value}"
    elif [[ "$value" != *"'"* ]]; then
        line="${key}='${value}'"
    else
        echo "  Value for $key contains a single quote ('), which .env files cannot store safely." >&2
        echo "  Edit $file by hand, or choose a value without a single quote." >&2
        return 1
    fi

    tmp="$(mktemp)"
    ENV_LINE="$line" awk -v k="$key" '
        BEGIN { l = ENVIRON["ENV_LINE"] }
        index($0, k "=") == 1 { if (!done) { print l; done = 1 }; next }
        { print }
        END { if (!done) print l }
    ' "$file" > "$tmp"
    # cat (not mv) keeps the original file permissions (setup.sh uses 600)
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

# Remove KEY from an env file (no-op if missing).
env_unset() {
    local key="$1"
    local file="$2"
    local tmp

    [[ -f "$file" ]] || return 0
    tmp="$(mktemp)"
    awk -v k="$key" 'index($0, k "=") != 1' "$file" > "$tmp"
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

# Current download client from .env (defaults to qbittorrent).
get_download_client() {
    local file="$1"
    local client
    client="$(env_get DOWNLOAD_CLIENT "$file")"
    case "$client" in
        sabnzbd|usenet) echo "sabnzbd" ;;
        *) echo "qbittorrent" ;;
    esac
}

# Switch .env to a download client. Writes DOWNLOAD_CLIENT and adds/removes
# the COMPOSE_FILE line that layers in docker-compose.usenet.yml.
apply_download_client() {
    local client="$1"
    local file="$2"

    case "$client" in
        sabnzbd)
            env_set DOWNLOAD_CLIENT sabnzbd "$file"
            env_set COMPOSE_FILE "$USENET_COMPOSE_FILE_VALUE" "$file"
            ;;
        qbittorrent)
            env_set DOWNLOAD_CLIENT qbittorrent "$file"
            if [[ "$(env_get COMPOSE_FILE "$file")" == "$USENET_COMPOSE_FILE_VALUE" ]]; then
                env_unset COMPOSE_FILE "$file"
            fi
            ;;
        *)
            echo "Unknown download client: $client" >&2
            return 1
            ;;
    esac
}

# Containers that must be running for the chosen download client.
download_client_containers() {
    if [[ "$1" == "sabnzbd" ]]; then
        echo "sabnzbd"
    else
        echo "gluetun qbittorrent"
    fi
}

# Prints the names of required Usenet settings that are still empty.
usenet_missing_settings() {
    local file="$1"
    local key
    for key in USENET_HOST USENET_USERNAME USENET_PASSWORD INDEXER_URL INDEXER_API_KEY; do
        if [[ -z "$(env_get "$key" "$file")" ]]; then
            echo "$key"
        fi
    done
}

# Read one answer from the keyboard, even when the script itself is piped
# (curl ... | bash). Usage: _ask VAR "Prompt" [default] [secret]
_ask() {
    local __var="$1"
    local prompt="$2"
    local default="${3:-}"
    local secret="${4:-}"
    local answer="" input="/dev/stdin"

    if [[ -r /dev/tty ]]; then
        input="/dev/tty"
    fi
    if [[ -n "$default" ]]; then
        prompt="$prompt [$default]"
    fi

    if [[ -n "$secret" ]]; then
        read -r -s -p "  $prompt: " answer < "$input"
        echo ""
    else
        read -r -p "  $prompt: " answer < "$input"
    fi
    printf -v "$__var" '%s' "${answer:-$default}"
}

_ask_required() {
    local __var="$1"
    local prompt="$2"
    local default="${3:-}"
    local secret="${4:-}"
    local value=""

    while [[ -z "$value" ]]; do
        _ask value "$prompt" "$default" "$secret"
        if [[ -z "$value" ]]; then
            echo "    This one is required. Please try again."
        fi
    done
    printf -v "$__var" '%s' "$value"
}

# Interactive prompt for the Usenet provider (news server). Saves to .env.
prompt_usenet_provider() {
    local file="$1"
    local host port ssl_answer ssl user pass conns

    echo "  Provider (from your provider's welcome email or account page):"
    _ask_required host "Server address (e.g. news.example.com)" "$(env_get USENET_HOST "$file")"
    _ask port "Port (563 is the usual secure port)" "$(env_get USENET_PORT "$file" | sed 's/^$/563/')"
    _ask ssl_answer "Use SSL encryption? (Y/n)" "Y"
    if [[ "$ssl_answer" =~ ^[Nn] ]]; then ssl=0; else ssl=1; fi
    _ask_required user "Username" "$(env_get USENET_USERNAME "$file")"
    _ask_required pass "Password (hidden as you type)" "" secret
    _ask conns "Connections (check your plan; 20 is safe for most)" "$(env_get USENET_CONNECTIONS "$file" | sed 's/^$/20/')"

    env_set USENET_HOST "$host" "$file" &&
        env_set USENET_PORT "$port" "$file" &&
        env_set USENET_SSL "$ssl" "$file" &&
        env_set USENET_USERNAME "$user" "$file" &&
        env_set USENET_PASSWORD "$pass" "$file" &&
        env_set USENET_CONNECTIONS "$conns" "$file"
}

# Interactive prompt for the Usenet indexer. Saves to .env.
prompt_usenet_indexer() {
    local file="$1"
    local idx_name idx_url idx_key

    echo "  Indexer (URL and API key from your indexer's profile or API page):"
    _ask idx_name "Name (anything you like, e.g. NZBgeek)" "$(env_get INDEXER_NAME "$file" | sed 's/^$/My Indexer/')"
    _ask_required idx_url "Website URL (e.g. https://api.nzbgeek.info)" "$(env_get INDEXER_URL "$file")"
    _ask_required idx_key "API key (hidden as you type)" "" secret

    env_set INDEXER_NAME "$idx_name" "$file" &&
        env_set INDEXER_URL "$idx_url" "$file" &&
        env_set INDEXER_API_KEY "$idx_key" "$file"
}

# Interactive prompt for Usenet provider + indexer details. Saves to .env.
prompt_usenet_details() {
    local file="$1"

    echo ""
    echo "  Usenet needs two accounts (see SETUP.md, \"Usenet: what you need\"):"
    echo "    1. A Usenet PROVIDER: the server you download from (paid)."
    echo "       Their welcome email lists a server address, username and password."
    echo "    2. An INDEXER: the search engine that finds things on Usenet."
    echo "       Its website shows a URL and an API key on your profile page."
    echo ""
    prompt_usenet_provider "$file" || return 1
    echo ""
    prompt_usenet_indexer "$file"
}

# Escape a string for use inside a JSON string literal.
json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/\\r}"
    printf '%s' "$s"
}
