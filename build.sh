#!/bin/zsh
# Compila a Coruja SBRLogic num .app.
#   ./build.sh                   compila em build/
#   ./build.sh instalar          compila, copia pra ~/Applications e abre
#   ./build.sh pacote            compila pra Mac Intel e Apple Silicon e gera o .dmg em dist/
#   ./build.sh publicar "notas"  pacote + release no GitHub: quem já tem a coruja atualiza sozinho
#                                (antes, suba CFBundleShortVersionString e CFBundleVersion no Info.plist)
set -euo pipefail
cd "${0:A:h}"

NOME="Coruja SBRLogic"
APP="build/$NOME.app"
BIN="$APP/Contents/MacOS/Coruja"
VERSAO=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ "${1:-}" == (pacote|publicar) ]]; then
  swiftc -O -parse-as-library -target arm64-apple-macos12.0 Coruja.swift Janela.swift Visual.swift -o build/Coruja-arm64
  # Intel no macOS 12: as Command Line Tools não trazem a biblioteca de compatibilidade x86_64.
  # Ela só corrige a concorrência do Swift (async/await), que o app não usa.
  swiftc -O -parse-as-library -target x86_64-apple-macos12.0 -runtime-compatibility-version none Coruja.swift Janela.swift Visual.swift -o build/Coruja-x86_64
  lipo -create build/Coruja-arm64 build/Coruja-x86_64 -output "$BIN"
else
  swiftc -O -parse-as-library -target "$(uname -m)-apple-macos12.0" Coruja.swift Janela.swift Visual.swift -o "$BIN"
fi
cp Info.plist "$APP/Contents/"
"$BIN" --desenhos build/arte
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

if [[ "${1:-}" == (pacote|publicar) ]]; then
  mkdir -p build/dmg dist
  cp -R "$APP" "Como instalar.txt" build/dmg/
  ln -s /Applications build/dmg/Aplicativos
  hdiutil create -quiet -volname "$NOME" -srcfolder build/dmg -ov -format UDZO build/Coruja-SBRLogic.dmg
  cp build/Coruja-SBRLogic.dmg "dist/Coruja-SBRLogic-$VERSAO.dmg"
  echo "pacote: dist/Coruja-SBRLogic-$VERSAO.dmg"
fi

if [[ "${1:-}" == publicar ]]; then
  BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Info.plist)
  REPO=$(/usr/libexec/PlistBuddy -c "Print CorujaAtualizacoes" Info.plist | sed -E 's#^https://github.com/([^/]+/[^/]+)/.*#\1#')
  ditto -c -k --keepParent "$APP" build/Coruja-SBRLogic.zip
  # A chave privada sai do Keychain direto pro app pelo stdin: não aparece em tela nem em argumento.
  ASSINATURA=$(security find-generic-password -s coruja-sbrlogic -a assinatura -w | "$BIN" --assinar build/Coruja-SBRLogic.zip)
  "$BIN" --conferir build/Coruja-SBRLogic.zip "$ASSINATURA" || { echo "a chave do Keychain não bate com a chave pública do app"; exit 1; }
  printf '{"versao":"%s","build":%s,"zip":"https://github.com/%s/releases/download/v%s/Coruja-SBRLogic.zip","assinatura":"%s"}\n' \
    "$VERSAO" "$BUILD" "$REPO" "$VERSAO" "$ASSINATURA" > build/coruja.json
  gh release create "v$VERSAO" build/Coruja-SBRLogic.zip build/coruja.json build/Coruja-SBRLogic.dmg \
    --repo "$REPO" --title "$NOME $VERSAO" --notes "${2:-Versão $VERSAO}"
  echo "publicada: https://github.com/$REPO/releases/tag/v$VERSAO"
fi
