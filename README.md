# Home Server Setup (Ubuntu MATE mini PC)

Runs on the mini PC: **Home Assistant**, local voice (**Whisper, Piper, openWakeWord**),
**Jellyfin**, **Pi-hole**, the **MagicMirror²** server, **qBittorrent behind NordVPN**
(via gluetun), **Sonarr / Radarr / Prowlarr / Bazarr**, and **Tailscale** for remote access.

| Service | Port |
|---|---|
| Home Assistant | 8123 |
| Jellyfin | 8096 |
| MagicMirror² | 8080 |
| Pi-hole admin | 8053 |
| qBittorrent | 8085 |
| Prowlarr | 9696 |
| Sonarr | 8989 |
| Radarr | 7878 |
| Bazarr | 6767 |

## Files

| File | What it is |
|---|---|
| `setup-server.sh` | One-time setup script |
| `docker-compose.yml` | Defines all the services |
| `env.example` | Your settings (time zone, media folder, voice model) |
| `magicmirror-config.js` | Starting MagicMirror layout: clock, calendar, weather |
| `get-nord-key.sh` | Fetches your NordVPN WireGuard key for gluetun |
| `bash-aliases.sh` | Shell aliases (copied from `yelrambob/ubuntu` `.bash_aliases`) — `source` it |
| `bash-functions.sh` | `lsn`/`cdn`/`pullgit`/`pushgit` helpers (from `.bash_functions`) — `source` it |
| `bash-email.sh` | `email`/`emn`/`getmail` Gmail helpers (from `.bash_email`) — `source` it |
| `bash-secrets.example.sh` | Template for the Gmail credentials the email helpers need (from `.bash_secrets.example`) |

## 1. Before you start

1. Install **Ubuntu MATE** (24.04 LTS or newer) on the mini PC. During install, choose
   "Install third-party software." Wipe Windows.
2. Plug it into the router with **Ethernet**.
3. In your router, give the mini PC a **DHCP reservation** (a fixed IP address).
   Everything else will point at this address, so it must not change.

## 2. Run the setup

Copy this folder to the mini PC, then in a terminal:

```bash
cd ~/homelab              # wherever you put the files
nano env.example          # change DATA_PATH if your media is on another drive
chmod +x setup-server.sh
sudo ./setup-server.sh
```

When it finishes it prints all the web addresses and the Pi-hole password.
**Log out and back in** so `docker` works without `sudo`.

## 3. Finish each service in the browser

**Home Assistant**: `http://SERVER-IP:8123`
1. Create your account.
2. Settings → Devices & Services → Add Integration → **Wyoming Protocol**.
   Add it three times: `127.0.0.1` port `10300` (Whisper), `10200` (Piper), `10400` (openWakeWord).
3. Settings → Voice assistants → Add assistant. Pick **faster-whisper** for
   speech-to-text and **piper** for text-to-speech.

**Jellyfin**: `http://SERVER-IP:8096`
1. Run the setup wizard. Add libraries pointing at `/data/media/movies`, `/data/media/tv`, `/data/media/music`.
2. Dashboard → Playback → Transcoding → Hardware acceleration: **VAAPI**,
   device `/dev/dri/renderD128`. Tick H.264 and HEVC decoding.

**Pi-hole**: `http://SERVER-IP:8053/admin`
1. Log in with the password the script printed (it's also in `/srv/homelab/.env`).
2. In your **router's** settings, set the DNS server to the mini PC's IP.
   Then every device in the apartment uses Pi-hole automatically.

**MagicMirror²**: `http://SERVER-IP:8080`
1. Edit `/srv/homelab/magicmirror/config/config.js` and swap in your calendar's iCal link.
2. `cd /srv/homelab && docker compose restart magicmirror`

**NordVPN + qBittorrent**: `http://SERVER-IP:8085`
1. Log in at my.nordaccount.com → NordVPN → **Set up NordVPN manually** → generate an access token.
2. On the server: `./get-nord-key.sh YOUR_TOKEN`. It prints your NordLynx private key.
3. Paste it into `/srv/homelab/.env` as `NORD_WIREGUARD_KEY=...`, then
   `cd /srv/homelab && docker compose up -d`.
4. Confirm the VPN works: `docker exec gluetun wget -qO- https://ipinfo.io/ip`.
   It must **not** be your home IP.
5. Log in to qBittorrent as `admin` with the temporary password from
   `docker logs qbittorrent 2>&1 | grep -i password`. Change it under Tools → Options → Web UI.
6. In Options → Downloads, set the default save path to `/data/torrents`.
   Sonarr and Radarr handle sorting and moving files into the library (next section).

Only qBittorrent goes through NordVPN. Home Assistant, Jellyfin, and Tailscale use
your normal connection. If the VPN drops, qBittorrent loses internet entirely
instead of falling back to your real IP.

*NordVPN doesn't support port forwarding.* Downloads work fine, but you'll connect
to fewer peers and seed less than you would with a forwarded port.

**Sonarr, Radarr, Prowlarr, Bazarr**: automatic TV and movies

Set them up in this order. Each one's API key is under Settings → General.

1. **Sonarr** `:8989` and **Radarr** `:7878`. Do the same steps in both:
   - Set up a login when prompted (Forms authentication).
   - Settings → Media Management → **Add Root Folder**: Sonarr `/data/media/tv`,
     Radarr `/data/media/movies`. Turn on **Rename Episodes/Movies**.
     Leave "Use Hardlinks instead of Copy" **on** (the default).
   - Settings → Download Clients → **+** → qBittorrent:
     host `gluetun`, port `8085`, your qBittorrent username and password.
     Category: `tv` in Sonarr, `movies` in Radarr.
2. **qBittorrent**: right-click Categories in the left panel → Add category.
   Create `tv` with save path `/data/torrents/tv` and `movies` with `/data/torrents/movies`.
3. **Prowlarr** `:9696`:
   - Settings → Apps → **+** Sonarr: Prowlarr server `http://prowlarr:9696`,
     Sonarr server `http://sonarr:8989`, plus Sonarr's API key. Do the same for
     Radarr with `http://radarr:7878`.
   - Indexers → **Add Indexer**. Add the trackers you use. Prowlarr syncs them
     into Sonarr and Radarr automatically.
4. **Bazarr** `:6767`:
   - Settings → Sonarr: host `sonarr`, port `8989`, API key. Same for Radarr: `radarr`, `7878`.
   - Settings → Languages: create a profile (e.g. English) and set it as the default.
   - Settings → Providers: add a subtitle source or two (OpenSubtitles.com needs a free account).
5. In Sonarr or Radarr, **Add New** → search for a show or movie → set the root folder → Add.
   It searches, sends the download to qBittorrent through the VPN, and when
   it finishes, hardlinks it into the library and renames it. Jellyfin picks it up.

How hardlinks work: the file shows up in both `torrents/` and `media/` but only
takes disk space once, so qBittorrent keeps seeding while Jellyfin plays it. That's
why everything mounts the same `/data` folder. Don't split them onto different drives.

**Tailscale**: reach everything from your phone or laptop anywhere
1. The setup script prints a login link at the end. Open it and approve the server.
2. Install the Tailscale app on your phone or laptop and sign in with the same account.
3. Use the server's Tailscale IP (`tailscale ip -4`, starts with 100.) in place of
   the home IP, e.g. `http://100.x.y.z:8096` for Jellyfin away from home.
4. **Ad-blocking everywhere (optional):** in the Tailscale admin console → DNS →
   add a nameserver with the server's 100.x IP and turn on "Override local DNS."
   Your phone then uses Pi-hole even on cellular.

Don't run the NordVPN app on the server itself. It would take over all of the
server's traffic and break Tailscale. Gluetun keeps the VPN confined to torrents.

## Everyday commands

Run these from `/srv/homelab`:

```bash
docker compose ps                         # what's running
docker compose logs -f jellyfin           # watch one service's logs
docker compose restart homeassistant      # restart one service
docker compose pull && docker compose up -d   # update everything
```

## Troubleshooting

- **Pi-hole won't start, "port 53 in use":** run `sudo ss -lunp | grep :53` to see
  what's holding the port. The script turns off Ubuntu's built-in DNS listener,
  but some setups also run `dnsmasq`.
- **Jellyfin transcoding fails:** run `vainfo` on the host. It should list
  H.264/HEVC profiles. If it errors, the GPU drivers aren't loading.
- **Voice is slow:** set `WHISPER_MODEL=tiny-int8` in `/srv/homelab/.env`,
  then run `docker compose up -d whisper`.
- **qBittorrent won't start:** it waits for gluetun to be healthy. Check
  `docker logs gluetun`. "Authentication failed" or handshake errors usually mean
  the key is wrong, so run `get-nord-key.sh` again.
- **Sonarr/Radarr say "path does not exist" or imports copy instead of hardlinking:**
  qBittorrent is saving outside `/data/torrents`. Check the category save paths.
- **Sonarr/Radarr can't connect to qBittorrent:** use host `gluetun`, not `qbittorrent`,
  because qBittorrent lives inside gluetun's network.
- **Internet stops working when the server is off:** that's Pi-hole being your DNS.
  Set a second Pi-hole on the TV box, or temporarily set the router's DNS back.
