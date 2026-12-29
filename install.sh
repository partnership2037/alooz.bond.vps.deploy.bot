#!/usr/bin/env bash
set -Eeuo pipefail

APP_DIR="/opt/alooz-vps-bot"
SERVICE="alooz-vps-bot"
NODE_MAJOR=20
ALOOZ_SECRET="alooz"

# ===== BOT.JS SOURCE URL =====
# Apnar bot.js er direct raw URL ekhane boshao (GitHub raw / pastebin raw / etc.)
BOT_JS_URL="${BOT_JS_URL:-}"
# ==============================

clear 2>/dev/null || true
printf '\n'
printf '  ╔══════════════════════════════════════════════╗\n'
printf '  ║              ALOOZ HOSTING                  ║\n'
printf '  ║          VPS DEPLOYMENT SYSTEM              ║\n'
printf '  ╚══════════════════════════════════════════════╝\n\n'

if [[ $EUID -ne 0 ]]; then
  echo "Please run as root: sudo bash install.sh"
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Unsupported operating system: /etc/os-release not found."
  exit 1
fi
. /etc/os-release
if [[ "${ID:-}" != "ubuntu" && "${ID:-}" != "debian" && " ${ID_LIKE:-} " != *"debian"* ]]; then
  echo "This installer supports Debian and Ubuntu only."
  exit 1
fi

detect_virtualization() {
  echo "Virtualization: $(systemd-detect-virt 2>/dev/null || echo unknown)"
  echo "Kernel: $(uname -r)"
  echo "Docker marker: $([[ -e /.dockerenv ]] && echo yes || echo no)"
  echo "LXC marker: $(grep -Eqi 'lxc' /proc/1/cgroup 2>/dev/null && echo yes || echo no)"
}
detect_virtualization

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates gnupg build-essential python3

if ! command -v node >/dev/null 2>&1 || [[ "$(node -p 'Number(process.versions.node.split(".")[0])' 2>/dev/null || echo 0)" -lt "$NODE_MAJOR" ]]; then
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/nodesource.gpg
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_20.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
  apt-get update
  apt-get install -y nodejs
fi

mkdir -p "$APP_DIR"

# ===== FIND BOT.JS RELIABLY =====
BOT_SOURCE=""
if [[ -f "./bot.js" ]]; then
  BOT_SOURCE="./bot.js"
elif [[ -f "$(dirname "$0")/bot.js" ]]; then
  BOT_SOURCE="$(dirname "$0")/bot.js"
elif [[ -n "$BOT_JS_URL" ]]; then
  echo "Downloading bot.js from URL..."
  curl -fsSL "$BOT_JS_URL" -o "$APP_DIR/bot.js"
  BOT_SOURCE="$APP_DIR/bot.js"
else
  echo "ERROR: bot.js not found locally and BOT_JS_URL not set."
  echo "Place bot.js next to install.sh OR set BOT_JS_URL to a raw download link."
  exit 1
fi

if [[ "$BOT_SOURCE" != "$APP_DIR/bot.js" ]]; then
  cp "$BOT_SOURCE" "$APP_DIR/bot.js"
fi
# ===============================

cd "$APP_DIR"
npm init -y >/dev/null
npm install --omit=dev discord.js@14

read -r -p "Discord Bot Token: " BOT_TOKEN
read -r -p "Discord Application ID: " APP_ID
read -r -p "Guild ID for instant command updates (optional, Enter for global): " GUILD_ID

if [[ -z "$BOT_TOKEN" || -z "$APP_ID" ]]; then
  echo "Token and Application ID are required."
  exit 1
fi
if ! [[ "$APP_ID" =~ ^[0-9]{17,20}$ ]]; then
  echo "Application ID must be a valid Discord snowflake ID."
  exit 1
fi

export BOT_TOKEN APP_ID GUILD_ID
node <<'NODE'
const fs = require("fs");
fs.writeFileSync("config.json", JSON.stringify({
  token: process.env.BOT_TOKEN,
  ownerId: "1393482482917314681",
  applicationId: process.env.APP_ID,
  guildId: process.env.GUILD_ID || ""
}, null, 2), { mode: 0o600 });
NODE
unset BOT_TOKEN

chmod 600 "$APP_DIR/config.json"

# ===== START BOT (systemd if available, else nohup) =====
if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
  cat >/etc/systemd/system/${SERVICE}.service <<EOF
[Unit]
Description=ALOOZ HOSTING VPS Deploy Discord Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
ExecStart=$(command -v node) ${APP_DIR}/bot.js
Restart=always
RestartSec=5
User=root
Environment=NODE_ENV=production
Environment=ALOOZ_SECRET=${ALOOZ_SECRET}
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now "$SERVICE"
  sleep 2
  systemctl --no-pager --full status "$SERVICE" || true
else
  echo "systemd not available (Railway/container). Starting bot in background..."
  pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
  cd "$APP_DIR"
  ALOOZ_SECRET="$ALOOZ_SECRET" NODE_ENV=production nohup node "$APP_DIR/bot.js" > "$APP_DIR/bot.log" 2>&1 &
  sleep 2
  echo "Bot started in background. Logs: $APP_DIR/bot.log"
  tail -n 20 "$APP_DIR/bot.log" || true
fi
# =====================================================

echo
echo "Installation complete."

management_panel() {
  while true; do
    echo
    echo "╔══════════════════════════════════════════════╗"
    echo "║          ALOOZ HOSTING MANAGEMENT            ║"
    echo "╠══════════════════════════════════════════════╣"
    echo "║ 1. Reset Bot Token                           ║"
    echo "║ 2. Restart Bot                               ║"
    echo "║ 3. Bot Status                                ║"
    echo "║ 4. Reinstall Full Bot System                 ║"
    echo "║ 5. Uninstall Full Bot System                 ║"
    echo "║ 6. VPS Resource                              ║"
    echo "║ 7. Update Full Bot System                    ║"
    echo "║ 0. Exit                                      ║"
    echo "╚══════════════════════════════════════════════╝"
    read -r -p "Select option: " choice
    case "$choice" in
      1)
        read -r -p "New Discord Bot Token: " NEW_TOKEN
        read -r -p "Discord Application ID: " NEW_APP
        read -r -p "Guild ID (optional): " NEW_GUILD
        if [[ -n "$NEW_TOKEN" && "$NEW_APP" =~ ^[0-9]{17,20}$ ]]; then
          NEW_TOKEN="$NEW_TOKEN" NEW_APP="$NEW_APP" NEW_GUILD="$NEW_GUILD" node -e '
            const fs=require("fs");
            fs.writeFileSync(process.argv[1],JSON.stringify({
              token:process.env.NEW_TOKEN,
              ownerId:"1393482482917314681",
              applicationId:process.env.NEW_APP,
              guildId:process.env.NEW_GUILD||""
            },null,2),{mode:0o600});
          ' "$APP_DIR/config.json"
          if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
            systemctl restart "$SERVICE"
          else
            pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
            sleep 1
            cd "$APP_DIR"
            ALOOZ_SECRET="$ALOOZ_SECRET" NODE_ENV=production nohup node "$APP_DIR/bot.js" > "$APP_DIR/bot.log" 2>&1 &
          fi
          echo "Token updated. Owner ID remains locked to 1393482482917314681."
        else echo "Invalid input; credentials unchanged."; fi
        ;;
      2)
        if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
          systemctl restart "$SERVICE"
        else
          pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
          sleep 1
          cd "$APP_DIR"
          ALOOZ_SECRET="$ALOOZ_SECRET" NODE_ENV=production nohup node "$APP_DIR/bot.js" > "$APP_DIR/bot.log" 2>&1 &
        fi
        echo "Restart requested." ;;
      3)
        if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
          systemctl --no-pager --full status "$SERVICE" || true
          echo "Recent logs:"
          journalctl -u "$SERVICE" -n 12 --no-pager || true
        else
          echo "Bot processes:"
          pgrep -af "${APP_DIR}/bot.js" || echo "Not running."
          echo "Recent logs:"
          tail -n 20 "$APP_DIR/bot.log" 2>/dev/null || true
        fi ;;
      4)
        echo "This reinstalls the bot application only; it does NOT reinstall the VPS operating system."
        read -r -p "Type REINSTALL to continue: " confirm
        if [[ "$confirm" == "REINSTALL" ]]; then
          if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
            systemctl stop "$SERVICE" || true
          else
            pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
          fi
          cd "$APP_DIR"
          npm install --omit=dev discord.js@14
          if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
            systemctl start "$SERVICE"
          else
            ALOOZ_SECRET="$ALOOZ_SECRET" NODE_ENV=production nohup node "$APP_DIR/bot.js" > "$APP_DIR/bot.log" 2>&1 &
          fi
          echo "Bot application reinstalled. Existing config preserved."
        fi ;;
      5)
        echo "This removes only ALOOZ bot files and its systemd service, not the VPS or user data."
        read -r -p "Type UNINSTALL to continue: " confirm
        if [[ "$confirm" == "UNINSTALL" ]]; then
          if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
            systemctl disable --now "$SERVICE" || true
            rm -f "/etc/systemd/system/${SERVICE}.service"
            systemctl daemon-reload
          else
            pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
          fi
          rm -rf "$APP_DIR"
          echo "ALOOZ bot system removed."
          exit 0
        fi ;;
      6)
        echo "=== CPU ==="; nproc
        echo "=== RAM ==="; free -h
        echo "=== DISK ==="; df -hT
        echo "=== LOAD ==="; uptime
        echo "=== VIRTUALIZATION ==="; detect_virtualization ;;
      7)
        echo "Update dependencies and restart the bot."
        cd "$APP_DIR"
        npm install --omit=dev discord.js@14
        if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
          systemctl restart "$SERVICE"
        else
          pkill -f "${APP_DIR}/bot.js" 2>/dev/null || true
          sleep 1
          ALOOZ_SECRET="$ALOOZ_SECRET" NODE_ENV=production nohup node "$APP_DIR/bot.js" > "$APP_DIR/bot.log" 2>&1 &
        fi
        echo "Update completed." ;;
      0) echo "Management panel closed."; break ;;
      *) echo "Invalid option." ;;
    esac
  done
}

management_panel