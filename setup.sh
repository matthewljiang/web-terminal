#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NODE_BIN="$(command -v node || true)"
SERVICE_NAME="web-terminal"
PORT="${PORT:-3000}"

# ── Validation ────────────────────────────────────────────────────────────────

if [[ -z "$NODE_BIN" ]]; then
  echo "Error: node not found in PATH. Install Node.js and try again." >&2
  exit 1
fi

# ── OS detection ──────────────────────────────────────────────────────────────

OS="$(uname -s)"
case "$OS" in
  Darwin) install_macos ;;
  Linux)  install_linux ;;
  *)
    echo "Error: unsupported OS '$OS'. Only macOS and Linux are supported." >&2
    exit 1
    ;;
esac

# ── macOS — launchd LaunchAgent ───────────────────────────────────────────────

install_macos() {
  local plist_dir="$HOME/Library/LaunchAgents"
  local plist="$plist_dir/com.user.$SERVICE_NAME.plist"
  local log_dir="$HOME/Library/Logs/$SERVICE_NAME"

  mkdir -p "$plist_dir" "$log_dir"

  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.user.$SERVICE_NAME</string>
  <key>ProgramArguments</key>
  <array>
    <string>$NODE_BIN</string>
    <string>$SCRIPT_DIR/server.js</string>
  </array>
  <key>WorkingDirectory</key>
  <string>$SCRIPT_DIR</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PORT</key>
    <string>$PORT</string>
    <key>PATH</key>
    <string>$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$log_dir/stdout.log</string>
  <key>StandardErrorPath</key>
  <string>$log_dir/stderr.log</string>
</dict>
</plist>
PLIST

  # Unload any existing instance before reloading
  launchctl unload "$plist" 2>/dev/null || true
  launchctl load -w "$plist"

  echo "✓ LaunchAgent installed and started."
  echo "  Logs : $log_dir/"
  echo "  URL  : http://localhost:$PORT"
  echo ""
  echo "  To stop    : launchctl unload ~/Library/LaunchAgents/com.user.$SERVICE_NAME.plist"
  echo "  To uninstall: rm ~/Library/LaunchAgents/com.user.$SERVICE_NAME.plist"
}

# ── Linux — systemd user service ─────────────────────────────────────────────

install_linux() {
  local unit_dir="$HOME/.config/systemd/user"
  local unit="$unit_dir/$SERVICE_NAME.service"

  mkdir -p "$unit_dir"

  cat > "$unit" <<UNIT
[Unit]
Description=Web Terminal Service
After=network.target

[Service]
Type=simple
WorkingDirectory=$SCRIPT_DIR
ExecStart=$NODE_BIN $SCRIPT_DIR/server.js
Restart=on-failure
RestartSec=5
Environment=PORT=$PORT
Environment=PATH=$(dirname "$NODE_BIN"):/usr/local/bin:/usr/bin:/bin

[Install]
WantedBy=default.target
UNIT

  systemctl --user daemon-reload
  systemctl --user enable "$SERVICE_NAME"
  systemctl --user restart "$SERVICE_NAME"

  # Ensure the service survives logout (requires lingering to be enabled)
  if command -v loginctl &>/dev/null; then
    loginctl enable-linger "$(whoami)" 2>/dev/null || true
  fi

  echo "✓ systemd user service installed and started."
  echo "  Status : systemctl --user status $SERVICE_NAME"
  echo "  Logs   : journalctl --user -u $SERVICE_NAME -f"
  echo "  URL    : http://localhost:$PORT"
  echo ""
  echo "  To stop    : systemctl --user stop $SERVICE_NAME"
  echo "  To uninstall: systemctl --user disable --now $SERVICE_NAME && rm $unit"
}
