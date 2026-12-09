<div align="center">
  <br>
  <a href="#one-command-install">
    <img src="https://img.shields.io/badge/MAC_MEDIA_STACK-00C853?style=for-the-badge&logo=apple&logoColor=white" alt="Mac Media Stack" height="40" />
  </a>
  <br><br>
  <strong>Self-hosted media server for macOS</strong>
  <br>
  <sub>Automatically find, download, and organize movies and TV shows.<br>Browse a Netflix-like interface, click what you want, and it handles the rest.</sub>
  <br><br>
  <img src="https://img.shields.io/badge/Docker-2496ED?style=flat-square&logo=docker&logoColor=white" />
  <img src="https://img.shields.io/badge/OrbStack-000000?style=flat-square&logo=data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMjQiIGhlaWdodD0iMjQiIHZpZXdCb3g9IjAgMCAyNCAyNCIgZmlsbD0ibm9uZSIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj48Y2lyY2xlIGN4PSIxMiIgY3k9IjEyIiByPSIxMCIgZmlsbD0id2hpdGUiLz48L3N2Zz4=&logoColor=white" />
  <img src="https://img.shields.io/badge/Plex-EBAF00?style=flat-square&logo=plex&logoColor=white" />
  <img src="https://img.shields.io/badge/Jellyfin-00A4DC?style=flat-square&logo=jellyfin&logoColor=white" />
  <img src="https://img.shields.io/badge/Sonarr-00CCFF?style=flat-square&logo=sonarr&logoColor=white" />
  <img src="https://img.shields.io/badge/Radarr-FFC230?style=flat-square&logo=radarr&logoColor=black" />
  <img src="https://img.shields.io/badge/qBittorrent-2F67BA?style=flat-square&logo=qbittorrent&logoColor=white" />
  <img src="https://img.shields.io/badge/SABnzbd-F5C800?style=flat-square&logoColor=black" />
  <img src="https://img.shields.io/badge/macOS-000000?style=flat-square&logo=apple&logoColor=white" />
  <br><br>
  <img src="https://img.shields.io/github/stars/liamvibecodes/mac-media-stack?style=flat-square&color=yellow" />
  <img src="https://img.shields.io/github/license/liamvibecodes/mac-media-stack?style=flat-square" />
  <br><br>
</div>

## Why This One?

There are dozens of *arr stack Docker Compose repos on GitHub. Almost all of them dump a compose file and leave you to figure out the rest. This one is different:

- **One command to install.** Clone, configure, and start everything with a single `curl | bash`. No 45-minute manual setup.
- **Auto-configures itself.** The configure script wires up Radarr, Sonarr, Prowlarr, Seerr, and qBittorrent via their APIs. No clicking through 6 different web UIs.
- **Built for macOS.** Native paths, launchd instead of systemd, OrbStack or Docker Desktop instead of bare Docker. Not a Linux guide with "should work on Mac" in the footnotes.
- **Self-healing.** Hourly health checks restart anything that goes down. VPN drops, container crashes, stalled downloads — handled automatically.

---

## What's Included

| Service | What It Does |
|---------|-------------|
| **Seerr** | Netflix-style UI for browsing and requesting movies/shows |
| **Plex** | Plays your media on any device (TV, phone, laptop) |
| **Jellyfin** | Open-source alternative to Plex (opt-in via `--jellyfin` flag) |
| **Radarr** | Automatically finds and downloads movies |
| **Sonarr** | Automatically finds and downloads TV shows |
| **Prowlarr** | Manages search indexers for Radarr/Sonarr |
| **qBittorrent** | Downloads torrents through a VPN tunnel (default) |
| **Gluetun** | VPN container (ProtonVPN WireGuard) so downloads are private (default) |
| **SABnzbd** | Downloads from Usenet instead of torrents (opt-in via `--usenet` flag, replaces qBittorrent + Gluetun) |
| **Bazarr** | Auto-fetches subtitles |
| **FlareSolverr** | Bypasses Cloudflare protection on certain indexers |
| **Watchtower** | Optional auto-updater (opt-in profile) |

## Requirements

- macOS (any recent version)
- [OrbStack](https://orbstack.dev) (recommended) or [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- [Plex Media Server](https://www.plex.tv/media-server-downloads/) installed, with a free Plex account, or Jellyfin (runs in Docker, no account needed)
- **One** of these, depending on how you want to download:
  - Torrents (default): ProtonVPN WireGuard credentials
  - Usenet (`--usenet`): a Usenet provider account and a Usenet indexer account (no VPN needed). See [SETUP.md](SETUP.md#usenet-what-you-need).

> **Why OrbStack?** It starts in ~2 seconds (vs 30s for Docker Desktop), uses ~1GB RAM (vs 4GB), and has 2-10x faster file I/O. It's a drop-in replacement that runs the same Docker commands. Docker Desktop works fine too.

## One-Command Install

Requires OrbStack (or Docker Desktop) and [Plex Media Server](https://www.plex.tv/media-server-downloads/) already installed. Handles everything else.

```bash
curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/bootstrap.sh | bash
```

Optional flags when running from a local clone:

```bash
bash bootstrap.sh --media-dir /Volumes/T9/Media --install-dir ~/mac-media-stack --non-interactive
bash bootstrap.sh --jellyfin  # use Jellyfin instead of Plex
bash bootstrap.sh --usenet    # use Usenet (SABnzbd) instead of torrents + VPN
```

Flags also work with the one-liner:

```bash
curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/bootstrap.sh | bash -s -- --usenet
```

## Update Existing Clone

Already cloned an older version and want the latest release tag without reinstalling?

One-liner (run inside your existing clone directory):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/scripts/update-to-latest-release.sh)
```

Local script (once present):

```bash
bash scripts/update-to-latest-release.sh
```

<details>
<summary>See it in action</summary>
<br>
<img src="demo.gif" alt="Mac Media Stack install demo" width="700" />
</details>

### Choosing Your Media Server

**Plex** (default) runs natively on macOS. Polished apps, easy remote streaming, free Plex account required.

**Jellyfin** is fully open source with no account needed. Add `--jellyfin` to the bootstrap command or set `MEDIA_SERVER=jellyfin` in `.env`. It runs as a Docker container alongside everything else.

### Choosing How You Download

**Torrents** (default) download from other people's computers. Your traffic goes through ProtonVPN (Gluetun) so your internet provider can't see it. Free indexers are set up for you.

**Usenet** downloads from big paid servers over an encrypted (SSL) connection, so no VPN container is needed. It's usually faster and more reliable, but you need two paid accounts: a Usenet **provider** (the server) and a Usenet **indexer** (the search engine). Add `--usenet` to the bootstrap command, or run `bash scripts/setup.sh --usenet`. The configure script then sets up SABnzbd with your provider login and adds your indexer to Prowlarr. Switch back any time with `bash scripts/setup.sh --torrent`.

Usenet mode never edits `docker-compose.yml`. It layers [`docker-compose.usenet.yml`](docker-compose.usenet.yml) on top (through a `COMPOSE_FILE` line in `.env`), which adds SABnzbd and keeps qBittorrent + Gluetun switched off.

## Manual Quick Start

If you prefer to run each step yourself:

```bash
git clone https://github.com/liamvibecodes/mac-media-stack.git
cd mac-media-stack
bash scripts/setup.sh        # creates folders, generates .env
# (Usenet instead? run: bash scripts/setup.sh --usenet)
# edit .env and add your VPN keys (Usenet: your provider + indexer details)
bash scripts/doctor.sh       # preflight validation before first boot
docker compose up -d         # start everything
# if MEDIA_SERVER=jellyfin in .env:
docker compose --profile jellyfin up -d
docker compose --profile autoupdate up -d watchtower  # optional auto-updates
bash scripts/configure.sh     # auto-configure all services
```

## Full Setup Guide

See [SETUP.md](SETUP.md) for the complete step-by-step walkthrough.
Pinned digest matrix: [IMAGE_LOCK.md](IMAGE_LOCK.md)

By default, Seerr is bound to `127.0.0.1` for safer local-only access. Set `SEERR_BIND_IP=0.0.0.0` in `.env` only if you intentionally want LAN exposure.

## Scripts

| Script | Purpose |
|--------|---------|
| `scripts/setup.sh` | Creates folder structure and .env file |
| `scripts/doctor.sh` | Runs preflight checks (runtime, env, compose, ports) |
| `scripts/configure.sh` | Auto-configures all service connections |
| `scripts/health-check.sh` | Checks if everything is running correctly |
| `scripts/auto-heal.sh` | Hourly self-healer (restarts VPN/containers if down) |
| `scripts/install-auto-heal.sh` | Installs auto-heal as a background job via launchd |
| `scripts/update-to-latest-release.sh` | Updates an older clone to the latest tagged release safely |
| `scripts/refresh-image-lock.sh` | Refreshes pinned image digests and regenerates IMAGE_LOCK.md |

## What It Looks Like

<img src="ui-flow.gif" alt="Request to streaming UI flow" width="700" />

## Day-to-Day Usage

| What | Where |
|------|-------|
| Browse and request movies/shows | http://localhost:5055 |
| Watch your media (Plex) | http://localhost:32400/web |
| Watch your media (Jellyfin) | http://localhost:8096 |

Everything else is automatic. Requests get searched, downloaded, imported, and subtitled without any manual steps.

## How It Works

<img src="flow.gif" alt="Request to streaming flow" width="700" />

```
You (Seerr) -> Radarr/Sonarr -> Prowlarr (search) -> qBittorrent (download via VPN) -> Plex (watch)
                                                        Bazarr (subtitles) ^

Usenet mode:
You (Seerr) -> Radarr/Sonarr -> Prowlarr (your indexer) -> SABnzbd (download via SSL) -> Plex (watch)
```

All services run as Docker containers. Plex runs natively on macOS (or Jellyfin runs in Docker if selected). In torrent mode, download traffic routes through ProtonVPN. In Usenet mode, SABnzbd connects straight to your provider over SSL. Everything else uses your normal internet connection.

## Looking for More?

Check out [mac-media-stack-advanced](https://github.com/liamvibecodes/mac-media-stack-advanced) for the full power-user setup with transcoding (Tdarr), TRaSH quality profiles (Recyclarr), Plex metadata automation (Kometa), download watchdog, VPN failover, automated backups, and optional music management (Lidarr + Tidarr for Hi-Res FLAC from Tidal).
Already running basic and want to migrate? Follow the upgrade guide: [mac-media-stack-advanced/UPGRADE.md](https://github.com/liamvibecodes/mac-media-stack-advanced/blob/main/UPGRADE.md).

## Companion Tools

| Tool | What It Does |
|------|-------------|
| [mac-media-stack-permissions](https://github.com/liamvibecodes/mac-media-stack-permissions) | Audit and fix file permissions across your stack |
| [mac-media-stack-backup](https://github.com/liamvibecodes/mac-media-stack-backup) | Automated backup and restore for configs and databases |

## Author

Built by [@liamvibecodes](https://github.com/liamvibecodes)

## License

[MIT](LICENSE)
