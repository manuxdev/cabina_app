#!/usr/bin/env bash
#
# build.sh - compila en release, arma Cabina.app y la firma ad-hoc.
# Uso:  bash packaging/build.sh
#
# Nota: el binario, el modulo de Swift y el identificador de bundle siguen
# llamandose GameHUD a proposito. Son internos; cambiarlos borraria los ajustes
# del usuario y obligaria a reinstalar el servicio de ventilador.
#
set -euo pipefail

cd "$(dirname "$0")/.."   # raiz del proyecto

echo "==> Compilando (release)..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)"

APP="Cabina.app"
echo "==> Armando $APP ..."
rm -rf "$APP" GameHUD.app          # limpiar el nombre anterior
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/GameHUD" "$APP/Contents/MacOS/GameHUD"
cp "$BIN/gamehud-fand" "$APP/Contents/Resources/gamehud-fand"   # daemon dentro de la app
cp packaging/Info.plist "$APP/Contents/Info.plist"

if [ -f packaging/AppIcon.icns ]; then
  cp packaging/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
  echo "    (aviso: falta packaging/AppIcon.icns; la app saldra con icono generico)"
fi

echo "==> Firmando (ad-hoc)..."
codesign --force --deep --sign - "$APP"

echo
echo "OK. App lista: $(pwd)/$APP"
echo "Para 'Abrir al iniciar sesion' muevela a Aplicaciones:"
echo "    mv \"$APP\" /Applications/"
echo
echo "Control de ventilador: abrela y en Ventiladores usa 'Instalar servicio...'"
echo "(pide admin una vez). El binario del daemon ya va dentro de la app."
