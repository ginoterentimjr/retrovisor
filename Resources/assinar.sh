#!/bin/bash
# Assina o aplicativo indicado com o certificado fixo deste Mac, criado na primeira vez.
# Com a assinatura sempre igual, o macOS mantém as permissões do Retrovisor entre as versões.
# A chave fica num chaveiro próprio, só deste usuário, e nunca sai do Mac.
# Uso: assinar.sh /caminho/Retrovisor.app
set -uo pipefail
APP="$1"; ID="br.com.ginoterentim.retrovisor"; NAME="Retrovisor (assinatura local)"
PASTA="$HOME/Library/Application Support/Retrovisor"; KC="$PASTA/assinatura.keychain-db"; SENHA="$PASTA/assinatura.senha"; LOG="$HOME/Library/Logs/Retrovisor.log"
mkdir -p "$PASTA" "$HOME/Library/Logs"; chmod 700 "$PASTA"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
log() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*" >> "$LOG"; }
identidade() { security find-identity -p codesigning "$KC" 2>/dev/null | grep "\"$NAME\"" | head -1 | awk '{print $2}'; }

if [ -f "$KC" ] && [ -f "$SENHA" ]; then security unlock-keychain -p "$(cat "$SENHA")" "$KC" >>"$LOG" 2>&1; fi
if [ -z "$(identidade)" ]; then
  log "Criando a assinatura deste Mac"
  security delete-keychain "$KC" >/dev/null 2>&1; rm -f "$KC"
  P=$(/usr/bin/openssl rand -hex 24); T=$(/usr/bin/openssl rand -hex 16)
  (umask 077; printf '%s' "$P" > "$SENHA")
  printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=%s\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$NAME" > "$TMP/c.cfg"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -keyout "$TMP/k.pem" -out "$TMP/c.pem" -config "$TMP/c.cfg" >>"$LOG" 2>&1 || { log "Falha ao criar o certificado"; exit 1; }
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/k.pem" -in "$TMP/c.pem" -name "$NAME" -out "$TMP/i.p12" -passout "pass:$T" >>"$LOG" 2>&1 || { log "Falha ao preparar o certificado"; exit 1; }
  security create-keychain -p "$P" "$KC" >>"$LOG" 2>&1 || { log "Falha ao criar o chaveiro"; exit 1; }
  security set-keychain-settings "$KC" >>"$LOG" 2>&1
  security unlock-keychain -p "$P" "$KC" >>"$LOG" 2>&1
  security import "$TMP/i.p12" -k "$KC" -P "$T" -T /usr/bin/codesign >>"$LOG" 2>&1 || { log "Falha ao guardar o certificado"; exit 1; }
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$P" "$KC" >/dev/null 2>>"$LOG"
fi
H=$(identidade); [ -n "$H" ] || { log "A assinatura deste Mac não foi encontrada"; exit 1; }
# O codesign só encontra a chave se o chaveiro estiver na lista de busca do usuário: entra agora e sai ao terminar.
LISTA=(); while IFS= read -r k; do k="${k#*\"}"; k="${k%\"*}"; [ -n "$k" ] && [ "$k" != "$KC" ] && LISTA+=("$k"); done < <(security list-keychains -d user)
devolver() { [ ${#LISTA[@]} -gt 0 ] && security list-keychains -d user -s "${LISTA[@]}" >>"$LOG" 2>&1; rm -rf "$TMP"; }
trap devolver EXIT; trap 'exit 1' INT TERM HUP
[ ${#LISTA[@]} -gt 0 ] || { log "A lista de chaveiros não pôde ser lida"; exit 1; }
security list-keychains -d user -s "${LISTA[@]}" "$KC" >>"$LOG" 2>&1
codesign --force --sign "$H" --keychain "$KC" --timestamp=none --identifier "$ID" "$APP" >>"$LOG" 2>&1 || { log "O codesign recusou a assinatura"; exit 1; }
codesign --verify --strict "$APP" >>"$LOG" 2>&1 || { log "A assinatura não passou na conferência"; exit 1; }
log "Assinado com $H"
