#!/bin/bash
# Instala (ou atualiza) o Retrovisor na pasta Aplicativos.
# Uso:  curl -fsSL https://raw.githubusercontent.com/ginoterentimjr/retrovisor/main/install.sh | bash
set -euo pipefail

URL="https://github.com/ginoterentimjr/retrovisor/releases/latest/download/Retrovisor.zip"
DEST="/Applications"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Baixando o Retrovisor…"
curl -fsSL "$URL" -o "$TMP/Retrovisor.zip"
ditto -x -k "$TMP/Retrovisor.zip" "$TMP"

if [ -d "$DEST/Retrovisor.app" ]; then
  echo "Atualizando a versão instalada…"
  OLD_AUTH="$(codesign -dvv "$DEST/Retrovisor.app" 2>&1 | grep -E '^Authority=' | head -1 || true)"
  NEW_AUTH="$(codesign -dvv "$TMP/Retrovisor.app" 2>&1 | grep -E '^Authority=' | head -1 || true)"
  pkill -x Retrovisor 2>/dev/null || true
  sleep 1
  rm -rf "$DEST/Retrovisor.app"
  # Se a assinatura mudou (ou é ad hoc), a permissão antiga não vale mais: limpa para o macOS pedir de novo.
  if [ "$OLD_AUTH" = "Authority=Retrovisor (assinatura local)" ]; then
    : # assinatura fixa deste Mac: o próprio app a recoloca ao abrir
  elif [ -z "$NEW_AUTH" ] || [ "$OLD_AUTH" != "$NEW_AUTH" ]; then
    tccutil reset ScreenCapture br.com.ginoterentim.retrovisor >/dev/null 2>&1 || true
    tccutil reset Accessibility br.com.ginoterentim.retrovisor >/dev/null 2>&1 || true
    echo "As permissões foram zeradas: o macOS vai pedir de novo (Gravação de Tela e, se usar o controle, Acessibilidade)."
  fi
fi

ditto "$TMP/Retrovisor.app" "$DEST/Retrovisor.app"
xattr -dr com.apple.quarantine "$DEST/Retrovisor.app" 2>/dev/null || true

echo "Pronto! Abrindo o Retrovisor…"
echo "Se o macOS pedir, ative o Retrovisor em Ajustes › Privacidade e Segurança › Gravação de Tela"
echo "e depois use \"Reabrir o Retrovisor\" (no ícone da barra de menus ou na própria miniatura)."
open "$DEST/Retrovisor.app"
