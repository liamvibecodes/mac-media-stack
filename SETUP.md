# Media Server Setup Guide

A personal media server that automatically finds, downloads, and organizes movies and TV shows. You browse a Netflix-like interface, click what you want, and it handles the rest.

**What you'll have when done:**
- Seerr: Netflix-style browsing and request UI (this is what you'll use day-to-day)
- Plex: Plays your media on any device (TV, phone, laptop)
- Everything else runs in the background automatically

**Time to complete:** About 20 minutes

---

## Quick Option: One-Command Install

If you already have OrbStack (or Docker Desktop) and Plex installed, you can run a single command that handles everything:

```bash
curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/bootstrap.sh | bash
```

It will prompt you for VPN keys (or your Usenet details, if you chose Usenet) and walk you through the Seerr login. If you'd rather do each step yourself, continue with the manual guide below.

You can also run it locally with custom paths:

```bash
bash bootstrap.sh --media-dir /Volumes/T9/Media --install-dir ~/mac-media-stack
```

To use Jellyfin instead of Plex:

```bash
bash bootstrap.sh --jellyfin
```

To download with Usenet instead of torrents (see [Choose How You Download](#choose-how-you-download) first):

```bash
curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/bootstrap.sh | bash -s -- --usenet
```

Flags can be combined, for example `--usenet --jellyfin`.

Already on an older clone and want the newest release tag:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/liamvibecodes/mac-media-stack/main/scripts/update-to-latest-release.sh)
```

---

## Choose Your Media Server

This stack supports two media servers. Pick one:

| | Plex (default) | Jellyfin |
|---|---|---|
| **Setup** | Install natively on macOS | Runs in Docker automatically |
| **Account** | Requires a free Plex account | No account needed |
| **Cost** | Free (Plex Pass optional) | Completely free and open source |
| **Remote streaming** | Built-in (Plex Pass for some features) | Requires manual reverse proxy |
| **Client apps** | Polished apps on every platform | Good apps, fewer platforms |

**Plex** is the default. Everything works out of the box with no changes.

**Jellyfin** is a fully open-source alternative. To use it, add the `--jellyfin` flag:

```bash
bash bootstrap.sh --jellyfin
```

Or for manual setup, set `MEDIA_SERVER=jellyfin` in your `.env` file.

---

## Choose How You Download

Radarr and Sonarr need somewhere to download from. This stack supports two ways. Pick one:

| | Torrents (default) | Usenet |
|---|---|---|
| **What it is** | Files are shared between ordinary people's computers | Files are stored on big commercial servers you download from directly |
| **Download app** | qBittorrent | SABnzbd |
| **Privacy** | Needs a VPN (ProtonVPN), set up for you | Encrypted (SSL) connection to your provider, no VPN needed |
| **Cost** | VPN subscription | Two subscriptions: a provider and an indexer |
| **Search sites** | Free public sites, set up for you | Your indexer, set up for you from your API key |
| **Speed** | Depends on how many people share the file | Usually uses your full internet speed |
| **You'll need** | 2 VPN values (Step 5A) | Provider login + indexer URL and API key (Step 5B) |

**Not sure?** If you already pay for ProtonVPN, stay with torrents. If someone gave you Usenet accounts, or you want faster and more reliable downloads, choose Usenet.

### Usenet: what you need

Usenet needs **two separate accounts**. They are different companies and do different jobs. Think of it like a library: the provider is the building full of books, the indexer is the catalogue that tells you which shelf a book is on.

**1. A Usenet provider** (the server you download from)

- It's a paid subscription. Well-known examples include Newshosting, Eweka, Frugal Usenet and UsenetServer (examples only, not recommendations).
- After signing up you get a welcome email or an account page with these details. Write them down:

| Detail | What it looks like | Where it goes |
|---|---|---|
| Server address | `news.example.com` | `USENET_HOST` |
| Port | Use the **SSL** port, usually `563` | `USENET_PORT` |
| Username | Your provider username (often **not** your email) | `USENET_USERNAME` |
| Password | Your provider password | `USENET_PASSWORD` |
| Connections | How many your plan allows (often 20 to 100). If unsure, use `20` | `USENET_CONNECTIONS` |

**2. A Usenet indexer** (the search engine)

- Usually a small yearly or lifetime fee. Well-known examples include NZBgeek, DrunkenSlug, NZBFinder and NZBPlanet (examples only; some only open sign-ups now and then).
- After signing up, open your **profile** or **API** page on the indexer's website. You need:

| Detail | What it looks like | Where it goes |
|---|---|---|
| Website / API URL | `https://api.nzbgeek.info` (check the indexer's API page; pasting the address with `/api` on the end is fine too) | `INDEXER_URL` |
| API key | A long string of letters and numbers | `INDEXER_API_KEY` |
| Name | Anything you like, e.g. `NZBgeek` | `INDEXER_NAME` |

You don't need to understand anything else. The configure script (Step 8) logs SABnzbd in to your provider, tests that the login works, adds your indexer to Prowlarr, and connects everything to Radarr and Sonarr.

---

## What You Need

- A Mac (any recent macOS)
- An internet connection
- At least 50GB free disk space (media libraries will need more)
- **Torrents (default):** your VPN keys (two values: a private key and an address)
- **Or Usenet:** your provider login and indexer API key (see [Usenet: what you need](#usenet-what-you-need))
- A free Plex account (create one at https://plex.tv if you don't have one), OR use Jellyfin (no account needed)

---

## Step 1: Install a Container Runtime

You need a container runtime to run the behind-the-scenes services. Pick one:

### Option A: OrbStack (Recommended)

OrbStack is faster and lighter than Docker Desktop (~2s startup, ~1GB RAM).

```bash
brew install --cask orbstack
```

Or download from https://orbstack.dev. Open it once after installing.

### Option B: Docker Desktop

1. Go to https://www.docker.com/products/docker-desktop/
2. Click "Download for Mac"
   - If you have an M-series Mac (M1, M2, M3, M4): choose "Apple Silicon"
   - If you're not sure, click the Apple icon top-left of your screen > "About This Mac" and check the chip
3. Open the downloaded `.dmg` file
4. Drag Docker to your Applications folder
5. Open Docker Desktop from Applications
6. It will ask for your password to install components. Enter it.
7. Wait for it to finish starting (the whale icon in your menu bar will stop animating)
8. In Docker Desktop settings (gear icon), go to "General" and make sure "Start Docker Desktop when you sign in" is checked

Both options use the same `docker` and `docker compose` commands. Everything in this guide works identically with either one.

---

## Step 2: Install Your Media Server

### Option A: Plex (default)

Plex is the app that actually plays your media on your TV, phone, etc.

1. Go to https://www.plex.tv/media-server-downloads/
2. Under "Plex Media Server", choose macOS
3. Open the downloaded file and drag Plex to Applications
4. Open Plex Media Server from Applications
5. It will appear as an icon in your menu bar (an orange arrow)
6. In Plex's menu bar icon, click "Open Plex" to open the web interface
7. Sign in with your Plex account
8. Skip the initial library setup for now (we'll point it at the right folders later)

### Option B: Jellyfin

No separate install needed. Jellyfin runs as a Docker container alongside the rest of the stack. Just make sure `MEDIA_SERVER=jellyfin` is set in your `.env` file (the `--jellyfin` flag does this automatically).

---

## Step 3: Download This Project

1. Open Terminal (search "Terminal" in Spotlight, or find it in Applications > Utilities)
2. Run these commands one at a time (copy and paste each line, then press Enter):

```bash
cd ~
git clone https://github.com/liamvibecodes/mac-media-stack.git
cd mac-media-stack
```

If you don't have git installed, your Mac will prompt you to install Command Line Tools. Click "Install" and wait, then run the commands again.

---

## Step 4: Run the Setup Script

This creates all the folders and prepares your configuration file.

```bash
bash scripts/setup.sh
```

**Using Usenet?** Run this instead:

```bash
bash scripts/setup.sh --usenet
```

You should see "Setup complete!" at the end.

> `--usenet` saves your choice in `.env` (`DOWNLOAD_CLIENT=sabnzbd` plus a `COMPOSE_FILE=...` line). That line is what tells Docker to start SABnzbd and skip qBittorrent and the VPN. Don't delete it. To go back to torrents later, run `bash scripts/setup.sh --torrent`.

---

## Step 5: Add Your Download Details

Do **5A** if you chose torrents (the default), or **5B** if you chose Usenet. Not both.

### Step 5A: Add Your VPN Keys (torrents)

You need two values from your ProtonVPN account: a **WireGuard Private Key** and a **WireGuard Address**. Get your WireGuard private key from https://account.protonvpn.com/downloads#wireguard-configuration, or use the ones provided to you.

1. Open the `.env` file in TextEdit:

```bash
open -a TextEdit .env
```

2. Find these two lines near the bottom:
```
WIREGUARD_PRIVATE_KEY=your_wireguard_private_key_here
WIREGUARD_ADDRESSES=your_wireguard_address_here
```

3. Replace the placeholder text with your actual values. For example:
```
WIREGUARD_PRIVATE_KEY=aBcDeFgHiJkLmNoPqRsTuVwXyZ1234567890abcdefg=
WIREGUARD_ADDRESSES=10.2.0.2/32
```

4. Save and close TextEdit (Cmd+S, then Cmd+Q)

### Step 5B: Add Your Usenet Details (Usenet)

You can skip this step: Step 8 will simply ask you for each value. If you'd rather fill them in now:

1. Open the `.env` file in TextEdit:

```bash
open -a TextEdit .env
```

2. Find the `USENET` section and fill in the values from [Usenet: what you need](#usenet-what-you-need). For example:
```
USENET_HOST=news.example.com
USENET_PORT=563
USENET_SSL=1
USENET_USERNAME=myusername
USENET_PASSWORD='my password'
USENET_CONNECTIONS=20
INDEXER_NAME=NZBgeek
INDEXER_URL=https://api.nzbgeek.info
INDEXER_API_KEY=0123456789abcdef0123456789abcdef
```

3. If a value has spaces or symbols in it (common in passwords), put single quotes around it, like `'my password'` above. A value can't contain a single quote (`'`) itself.

4. Leave the `WIREGUARD_` lines alone. They aren't used in Usenet mode.

5. Save and close TextEdit (Cmd+S, then Cmd+Q)

---

## Step 6: Start the Stack

Run preflight checks before first startup:

```bash
bash scripts/doctor.sh
```

Then start services:

```bash
docker compose up -d
```

If using Jellyfin, include the profile:

```bash
docker compose --profile jellyfin up -d
```

This will download everything it needs (about 2-3 GB, may take a few minutes on the first run). You'll see each service being created. After it starts, run the health check:

```bash
bash scripts/health-check.sh
```

Everything should show OK. If VPN shows FAIL, double-check your WireGuard keys in Step 5A. In Usenet mode the VPN check shows SKIP, which is expected, and you'll see `sabnzbd` in the list instead of `gluetun` and `qbittorrent`.

---

## Step 7: Set Up Media Libraries

### Plex

1. Open Plex in your browser: http://localhost:32400/web
2. Go to Settings (wrench icon) > Libraries > Add Library
3. Add a **Movies** library:
   - Type: Movies
   - Add folder: click "Browse" and navigate to your home folder > Media > Movies
4. Add a **TV Shows** library:
   - Type: TV Shows
   - Add folder: click "Browse" and navigate to your home folder > Media > TV Shows
5. That's it. Plex will automatically scan these folders whenever new media appears.

**Important:** Always access Plex at `http://localhost:32400/web` from the server Mac itself. This avoids the "Plex Pass" paywall for remote streaming setup.

### Jellyfin

1. Open Jellyfin in your browser: http://localhost:8096
2. Complete the initial setup wizard (language, create admin account)
3. Add a **Movies** library:
   - Content type: Movies
   - Folder: `/data/movies`
4. Add a **TV Shows** library:
   - Content type: Shows
   - Folder: `/data/tvshows`
5. Finish the wizard. Jellyfin will scan these folders automatically.

---

## Step 8: Auto-Configure Everything Else

This script automatically sets up all the connections between services. It configures the download client, indexers, and search providers so you don't have to touch any of that manually.

```bash
bash scripts/configure.sh
```

The script will:
- Configure the download client with the right settings (qBittorrent, or SABnzbd in Usenet mode)
- Set up the search indexers (where to find movies/shows)
- Connect everything together (Prowlarr, Radarr, Sonarr, Seerr)
- Ask you to sign in to Seerr with Plex or Jellyfin (one browser step)

**In Usenet mode** it also:
- Asks for any Usenet details you didn't put in `.env` in Step 5B (passwords and API keys are hidden as you type)
- **Tests your details before changing anything.** You'll see `OK  Usenet provider login works` and `OK  Usenet indexer API key works`
- If a test fails, it shows the reason (for example "Wrong api key") and asks you to type that part again. Answer `n` to stop; nothing will have been changed
- Logs SABnzbd in to your provider, adds your indexer to Prowlarr, and points Radarr and Sonarr at SABnzbd

**At the end**, if anything went wrong, you'll see a **"need attention"** list instead of "Configuration complete!". Fix each item and run `bash scripts/configure.sh` again. Running it more than once is safe.

At the end it will print your qBittorrent (or SABnzbd) password and save credentials/API keys to `<MEDIA_DIR>/state/first-run-credentials.txt` (mode `600`, default path `~/Media/state/first-run-credentials.txt`).

---
## Step 9: Install Auto-Healer (Optional but Recommended)

This installs a background job that checks your stack every hour. If the VPN goes down or a container stops, it automatically restarts it. Set it and forget it.

```bash
bash scripts/install-auto-heal.sh
```

Logs go to `<MEDIA_DIR>/logs/auto-heal.log` (default `~/Media/logs/auto-heal.log`) if you ever want to check what it's been doing.

To remove it later:
```bash
launchctl unload ~/Library/LaunchAgents/com.media-stack.auto-heal.plist
rm ~/Library/LaunchAgents/com.media-stack.auto-heal.plist
```

---

## You're Done!

**Day-to-day usage:**
- Open http://localhost:5055 (Seerr) to browse and request movies/shows
- Open http://localhost:32400/web (Plex) or http://localhost:8096 (Jellyfin) to watch your media
- Everything else is automatic

**Bookmarks to save:**

| What | URL |
|------|-----|
| Seerr (browse/request) | http://localhost:5055 |
| Plex (watch) | http://localhost:32400/web |
| Jellyfin (watch) | http://localhost:8096 |

You probably won't need these, but just in case:

| What | URL |
|------|-----|
| Radarr (movies admin) | http://localhost:7878 |
| Sonarr (TV admin) | http://localhost:8989 |
| qBittorrent (downloads, torrent mode) | http://localhost:8080 |
| SABnzbd (downloads, Usenet mode) | http://localhost:8085 |

**What happens automatically:**
- New requests in Seerr get searched and downloaded
- Downloads are automatically imported into Plex
- Subtitles are auto-fetched (English)
- If enabled, container updates happen at 4am daily (Watchtower)
- Everything survives reboots (OrbStack or Docker Desktop + Plex auto-start)
---

## Troubleshooting

**Nothing is working after reboot:**
Open OrbStack (or Docker Desktop). Wait 30 seconds. Run `bash scripts/health-check.sh`.

**VPN health check fails:**
Double-check your WireGuard keys in `.env`. Make sure there are no extra spaces. Then restart:
```bash
docker compose restart gluetun
```

**Downloads are stuck or slow:**
Open qBittorrent (http://localhost:8080) and check if torrents are active. If everything shows "stalled", the VPN tunnel may be down. Restart gluetun:
```bash
docker compose restart gluetun
```

**Usenet: "Usenet server test did not pass":**
SABnzbd couldn't log in to your provider. Open `.env` and check `USENET_HOST`, `USENET_PORT`, `USENET_USERNAME` and `USENET_PASSWORD` against your provider's welcome email. The port must be the SSL port (usually `563`) while `USENET_SSL=1`. Then run `bash scripts/configure.sh` again.

**Usenet: "Credentials appears to be invalid" or "Invalid API Key" for the indexer:**
Copy the API key again from your indexer's profile page into `INDEXER_API_KEY` in `.env`, check `INDEXER_URL`, then run `bash scripts/configure.sh` again.

**Usenet: downloads fail with "missing articles" or "out of retention":**
Your provider no longer has every piece of that file. Radarr/Sonarr will automatically try another release. If it keeps happening, consider adding a second (backup) provider in SABnzbd (http://localhost:8085 > Settings > Servers).

**Switching between torrents and Usenet:**
```bash
cd ~/mac-media-stack
docker compose down
bash scripts/setup.sh --usenet     # or: --torrent
docker compose up -d
bash scripts/configure.sh
```

**Plex doesn't see new movies:**
Plex scans periodically. To force a scan, open Plex, go to your library, and click the refresh icon. Or make sure the library folder paths are correct (Step 7).

**"Permission denied" errors:**
Make sure your PUID/PGID in `.env` match your Mac user. Run `id -u` in Terminal to check.

**Want to stop everything:**
```bash
cd ~/mac-media-stack
docker compose down
```

**Want to start everything again:**
```bash
cd ~/mac-media-stack
docker compose up -d
# If using Jellyfin:
docker compose --profile jellyfin up -d
```

**Need help?**
Run the health check and share a screenshot with whoever set this up for you:
```bash
bash scripts/health-check.sh
```
