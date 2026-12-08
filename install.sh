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
  pkill -x Retrovisor 2>/dev/null || true
  sleep 1
  rm -rf "$DEST/Retrovisor.app"
  # Cada versão nova é uma assinatura nova: limpa a permissão antiga para o macOS pedir de novo.
  tccutil reset ScreenCapture br.com.ginoterentim.retrovisor >/dev/null 2>&1 || true
  tccutil reset Accessibility br.com.ginoterentim.retrovisor >/dev/null 2>&1 || true
fi

ditto "$TMP/Retrovisor.app" "$DEST/Retrovisor.app"
xattr -dr com.apple.quarantine "$DEST/Retrovisor.app" 2>/dev/null || true

echo "Pronto! Abrindo o Retrovisor…"
echo "Na primeira vez, permita o acesso em Ajustes do Sistema › Privacidade e Segurança › Gravação de Tela e abra o app de novo."
open "$DEST/Retrovisor.app"
