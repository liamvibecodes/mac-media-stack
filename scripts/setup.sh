#!/bin/bash
# Media Stack Setup Helper
# Creates all required folders and prepares the .env file.
# Usage: bash scripts/setup.sh [--media-dir DIR] [--usenet|--torrent] [--help]

set -e

YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m'

usage() {
    cat <<EOF
Usage: bash scripts/setup.sh [OPTIONS]

Creates Media folder structure and generates .env from .env.example.

Options:
  --media-dir DIR   Media root path (default: ~/Media)
  --usenet          Download with SABnzbd (Usenet) instead of qBittorrent + VPN
  --torrent         Download with qBittorrent + VPN (the default)
  --help            Show this help message

--usenet / --torrent also work on an existing .env to switch methods.
Without either flag, the current choice in .env is left unchanged.
EOF
}

MEDIA_DIR_OVERRIDE=""
DOWNLOAD_CLIENT_OVERRIDE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --media-dir)
            if [[ $# -lt 2 || "$2" == --* ]]; then
                echo "Missing value for --media-dir"
                usage
                exit 1
            fi
            MEDIA_DIR_OVERRIDE="$2"
            shift 2
            ;;
        --usenet)
            DOWNLOAD_CLIENT_OVERRIDE=sabnzbd
            shift
            ;;
        --torrent)
            DOWNLOAD_CLIENT_OVERRIDE=qbittorrent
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

echo ""
echo "=============================="
echo "  Media Stack Setup"
echo "=============================="
echo ""

# Detect current user and home directory
CURRENT_USER=$(whoami)
HOME_DIR=$(eval echo ~$CURRENT_USER)
MEDIA_DIR="${MEDIA_DIR_OVERRIDE:-$HOME_DIR/Media}"
MEDIA_DIR="${MEDIA_DIR/#\~/$HOME}"

echo "Detected user: $CURRENT_USER"
echo "Media folder will be: $MEDIA_DIR"
echo ""

# Get user ID
USER_PUID=$(id -u)
USER_PGID=$(id -g)

# Create folder structure
echo "Creating folders..."
mkdir -p "$MEDIA_DIR"/{config,Downloads,Movies,"TV Shows",logs}
mkdir -p "$MEDIA_DIR"/config/{qbittorrent,sabnzbd,prowlarr,sonarr,radarr,bazarr,seerr}
echo -e "  ${GREEN}Done${NC}"
echo ""

# Create .env from example if it doesn't exist
SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib/download-client.sh
source "$SCRIPT_DIR/scripts/lib/download-client.sh"
ENV_CREATED=false

if [[ -f "$SCRIPT_DIR/.env" ]]; then
    echo -e "${YELLOW}Note:${NC} .env already exists. Skipping creation."
    echo "  Edit it manually if you need to change values."
else
    echo "Creating .env file..."
    sed "s|/Users/YOURUSERNAME/Media|$MEDIA_DIR|g" "$SCRIPT_DIR/.env.example" \
        | sed "s|PUID=501|PUID=$USER_PUID|g" \
        | sed "s|PGID=20|PGID=$USER_PGID|g" \
        > "$SCRIPT_DIR/.env"
    chmod 600 "$SCRIPT_DIR/.env"
    ENV_CREATED=true
    echo -e "  ${GREEN}Done${NC}"
fi

# Download method switch (only touches .env when a flag was given)
if [[ -n "$DOWNLOAD_CLIENT_OVERRIDE" ]]; then
    apply_download_client "$DOWNLOAD_CLIENT_OVERRIDE" "$SCRIPT_DIR/.env"
    if [[ "$DOWNLOAD_CLIENT_OVERRIDE" == "sabnzbd" ]]; then
        echo -e "  ${GREEN}Download method:${NC} Usenet (SABnzbd)"
    else
        echo -e "  ${GREEN}Download method:${NC} Torrent (qBittorrent + VPN)"
    fi
fi
DOWNLOAD_CLIENT="$(get_download_client "$SCRIPT_DIR/.env")"

if [[ "$ENV_CREATED" == true || -n "$DOWNLOAD_CLIENT_OVERRIDE" ]]; then
    echo ""
    if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
        echo -e "${YELLOW}IMPORTANT:${NC} You still need your Usenet details."
        echo "  Either fill in the USENET_* and INDEXER_* lines in .env now,"
        echo "  or just run scripts/configure.sh later and it will ask for them."
    else
        echo -e "${YELLOW}IMPORTANT:${NC} You still need to add your VPN keys to .env"
        echo "  Open .env in a text editor and fill in:"
        echo "    - WIREGUARD_PRIVATE_KEY"
        echo "    - WIREGUARD_ADDRESSES"
        echo "  (from your ProtonVPN account or provided to you)"
    fi
fi

echo ""
echo "=============================="
echo "  Setup complete!"
echo "=============================="
echo ""
echo "Next steps:"
if [[ "$DOWNLOAD_CLIENT" == "sabnzbd" ]]; then
    echo "  1. Add Usenet details to .env (or let configure.sh ask for them)"
else
    echo "  1. Add VPN keys to .env (if not already done)"
fi
echo "  2. Run: docker compose up -d"
echo "     (or: docker compose --profile jellyfin up -d if MEDIA_SERVER=jellyfin)"
echo "  3. Run: bash scripts/health-check.sh"
echo "  4. Follow the rest of SETUP.md for Plex + app configuration"
echo ""
