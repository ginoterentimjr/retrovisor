#!/bin/bash
# Espera o Retrovisor encerrar e troca o aplicativo. Se algo falhar, a versão anterior continua no lugar.
# Uso: trocar.sh <processo> <aplicativo novo> <aplicativo atual> <abrir|fechado>
LOG="$HOME/Library/Logs/Retrovisor.log"; log() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*" >> "$LOG"; }
NOVO="$2"; ATUAL="$3"; DIR="$(dirname "$ATUAL")"; VEM="$DIR/.Retrovisor-nova.app"; VAI="$DIR/.Retrovisor-anterior.app"
for _ in $(seq 1 100); do kill -0 "$1" 2>/dev/null || break; sleep 0.1; done
rm -rf "$VEM" "$VAI" 2>/dev/null
if ditto "$NOVO" "$VEM" 2>>"$LOG" && codesign --verify --strict "$VEM" 2>>"$LOG"; then
  xattr -dr com.apple.quarantine "$VEM" 2>/dev/null
  if mv "$ATUAL" "$VAI" 2>>"$LOG"; then
    if mv "$VEM" "$ATUAL" 2>>"$LOG"; then log "Aplicativo trocado"; rm -rf "$VAI" "$NOVO" 2>/dev/null; else mv "$VAI" "$ATUAL"; log "A troca falhou; a versão anterior voltou"; fi
  else log "Sem permissão para trocar o aplicativo"; fi
fi
rm -rf "$VEM" 2>/dev/null
[ "$4" = abrir ] && open "$ATUAL"
exit 0
