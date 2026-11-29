#!/bin/zsh
# Compila a Coruja SBRLogic num .app.
#   ./build.sh            compila em build/
#   ./build.sh instalar   compila, copia pra ~/Applications e abre
set -euo pipefail
cd "${0:A:h}"

NOME="Coruja SBRLogic"
APP="build/$NOME.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14.0" Coruja.swift -o "$APP/Contents/MacOS/Coruja"
cp Info.plist "$APP/Contents/"
"$APP/Contents/MacOS/Coruja" --desenhos build/arte
iconutil -c icns build/arte/Coruja.iconset -o "$APP/Contents/Resources/Coruja.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "pronto: $APP"

if [[ "${1:-}" == instalar ]]; then
  pkill -x Coruja 2>/dev/null && sleep 1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$NOME.app"
  cp -R "$APP" ~/Applications/
  open ~/Applications/"$NOME.app"
  echo "instalada em ~/Applications/$NOME.app"
fi
