#!/usr/bin/env bash
#
# uninstall_daemon.sh - quita el LaunchDaemon de control de ventilador.
# Uso:  sudo bash packaging/uninstall_daemon.sh
#
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    echo "Ejecuta con sudo:  sudo bash packaging/uninstall_daemon.sh"
    exit 1
fi

PLIST="/Library/LaunchDaemons/com.manu.gamehud.fand.plist"

echo "==> Descargando y borrando daemon..."
launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
rm -f "/Library/Application Support/GameHUD/gamehud-fand"

echo "OK. Daemon desinstalado. El ventilador queda en control automatico de macOS."
