#!/usr/bin/env bash
#
# install_daemon.sh - instala gamehud-fand como LaunchDaemon root.
# Uso:  sudo bash packaging/install_daemon.sh /ruta/a/gamehud-fand
#
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    echo "Ejecuta con sudo:  sudo bash packaging/install_daemon.sh \"\$BIN/gamehud-fand\""
    exit 1
fi

SRC="${1:-}"
if [ -z "$SRC" ] || [ ! -f "$SRC" ]; then
    echo "Falta la ruta al binario gamehud-fand (lo imprime build.sh)."
    exit 1
fi

REAL_USER="${SUDO_USER:-$USER}"
SUPPORT="/Users/$REAL_USER/Library/Application Support/GameHUD"
DEST_DIR="/Library/Application Support/GameHUD"
DEST="$DEST_DIR/gamehud-fand"
PLIST="/Library/LaunchDaemons/com.manu.gamehud.fand.plist"

echo "==> Copiando binario a $DEST"
mkdir -p "$DEST_DIR"
cp "$SRC" "$DEST"
chown root:wheel "$DEST"
chmod 755 "$DEST"

echo "==> Escribiendo LaunchDaemon $PLIST"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.manu.gamehud.fand</string>
    <key>ProgramArguments</key>
    <array>
        <string>$DEST</string>
        <string>$SUPPORT</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardErrorPath</key>
    <string>/tmp/gamehud-fand.log</string>
</dict>
</plist>
EOF

chown root:wheel "$PLIST"
chmod 644 "$PLIST"

echo "==> Cargando en launchd"
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"

echo "OK. Daemon instalado y activo (arranca solo al iniciar)."
echo "Config del usuario: $SUPPORT"
echo "Log: /tmp/gamehud-fand.log"
echo "El control solo actua cuando lo activas desde el menu de la app."
