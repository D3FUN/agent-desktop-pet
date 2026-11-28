#!/bin/bash
# Собирает ClaudePet.app.
#   ./run.sh              — собрать и запустить из папки build
#   ./run.sh --build-only — только собрать
#   ./run.sh install      — собрать, установить в Программы и запустить установленную копию
set -euo pipefail
cd "$(dirname "$0")"

APP="build/ClaudePet.app"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/ClaudePet"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClaudePet"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Разрешение Accessibility привязано к подписи. С постоянным сертификатом
# (scripts/make-signing-cert.sh или сертификат разработчика) оно переживает пересборку;
# с ad-hoc подписью ("-") его придётся выдавать заново.
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
fi
if [ -z "$IDENTITY" ]; then
  # Свой самоподписанный сертификат не «доверенный», поэтому ищем без -v.
  IDENTITY="$(security find-identity -p codesigning 2>/dev/null \
    | awk -F'"' '/ClaudePet Local/ {print $2; exit}')"
fi
if ! codesign --force --sign "${IDENTITY:--}" --identifier com.claudepet.ClaudePet "$APP"; then
  echo ""
  echo "Не удалось подписать сертификатом «${IDENTITY}»."
  echo "Связка ключей должна разрешить codesign пользоваться ключом: запустите ./run.sh install"
  echo "в Терминале и в появившемся окне нажмите «Разрешить всегда» (нужен пароль входа в Mac)."
  exit 1
fi
echo "Собрано: $APP (подпись: ${IDENTITY:-ad-hoc})"

case "${1:-}" in
  --build-only)
    ;;
  install)
    # /Applications, если туда можно писать, иначе ~/Applications (без пароля).
    DEST="/Applications"
    [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
    pkill -x ClaudePet 2>/dev/null || true
    sleep 0.3
    rm -rf "$DEST/ClaudePet.app"
    cp -R "$APP" "$DEST/"
    echo "Установлено: $DEST/ClaudePet.app"
    open "$DEST/ClaudePet.app"
    ;;
  *)
    pkill -x ClaudePet 2>/dev/null || true
    sleep 0.3
    open "$APP"
    ;;
esac
