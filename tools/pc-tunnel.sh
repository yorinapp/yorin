#!/usr/bin/env bash
# A background SSH tunnel from this Mac to the build PC, started by launchd (not by any app).
#
# Why: apps without macOS "Local Network" permission (NEXUS is unsigned, so macOS never offers it) get
# "No route to host" for devices on the home network, but may always reach localhost. launchd keeps one SSH
# connection to the PC open and offers it on 127.0.0.1:2222; tools/remote-build.sh talks to "winpc" there.
#
#   tools/pc-tunnel.sh install <pc-ip> [pc-user]   write the ssh hosts and the LaunchAgent, start it
#   tools/pc-tunnel.sh status                      is the tunnel up?
#   tools/pc-tunnel.sh uninstall                   stop it and remove the LaunchAgent (ssh hosts stay)
#
# Run it in Terminal (not from a NEXUS session). Uses the key ~/.ssh/yorin_pc.
set -euo pipefail
label="app.yorin.pc-tunnel"
plist="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/yorin-pc-tunnel.log"
port=2222

case "${1:-}" in
  install)
    ip="${2:?usage: pc-tunnel.sh install <pc-ip> [pc-user]}"
    user="${3:-mares}"
    cfg="$HOME/.ssh/config"
    touch "$cfg"
    # Replace any earlier Yorin block (from "# Yorin remote builds" up to the next blank line).
    awk 'BEGIN{skip=0} /^# Yorin remote builds/{skip=1} skip && /^$/{skip=0; next} !skip' "$cfg" > "$cfg.tmp"
    cat >> "$cfg.tmp" <<EOF
# Yorin remote builds (tools/pc-tunnel.sh). "winpc" is the PC through the launchd tunnel on localhost:$port;
# "winpc-direct" is the PC itself, used by the tunnel.
Host winpc-direct
  HostName $ip
  User $user
  IdentityFile ~/.ssh/yorin_pc
  IdentitiesOnly yes
  ServerAliveInterval 20
  ServerAliveCountMax 3
Host winpc
  HostName 127.0.0.1
  Port $port
  HostKeyAlias $ip
  User $user
  IdentityFile ~/.ssh/yorin_pc
  IdentitiesOnly yes
  ServerAliveInterval 30

EOF
    mv "$cfg.tmp" "$cfg"
    chmod 600 "$cfg"
    mkdir -p "$(dirname "$plist")" "$(dirname "$log")"
    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/ssh</string><string>-N</string>
    <string>-o</string><string>BatchMode=yes</string>
    <string>-o</string><string>ExitOnForwardFailure=yes</string>
    <string>-o</string><string>ConnectTimeout=10</string>
    <string>-L</string><string>127.0.0.1:$port:127.0.0.1:22</string>
    <string>winpc-direct</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>15</integer>
  <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
EOF
    plutil -lint "$plist" >/dev/null
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$plist"
    echo "pc-tunnel: installed; checking..."
    sleep 5
    exec "$0" status
    ;;
  status)
    launchctl print "gui/$(id -u)/$label" 2>/dev/null | grep -E "^\s*(state|pid) =" || echo "pc-tunnel: not loaded"
    if ssh -o BatchMode=yes -o ConnectTimeout=5 winpc 'echo "pc-tunnel: up, reached $(whoami) on $(hostname)"' 2>/dev/null; then :; else
      echo "pc-tunnel: PC not reachable through the tunnel (PC off or asleep?). Last log lines:"
      tail -3 "$log" 2>/dev/null || true
    fi
    ;;
  uninstall)
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    rm -f "$plist"
    echo "pc-tunnel: removed (the winpc hosts stay in ~/.ssh/config)"
    ;;
  *) echo "usage: pc-tunnel.sh install <pc-ip> [pc-user] | status | uninstall" >&2; exit 2 ;;
esac
