#!/bin/bash
# Prova completa num Mac de testes: instala uma versão antiga, publica uma nova numa fonte local e confere a troca.
set -uo pipefail
cd "$(dirname "$0")/.."
A=/Applications/Retrovisor.app; W=$(mktemp -d); LOG="$HOME/Library/Logs/Retrovisor.log"; ID=br.com.ginoterentim.retrovisor; F=0
ok() { if eval "$2"; then echo "ok      $1"; else echo "FALHOU  $1"; F=1; tail -8 "$LOG" | sed "s/^/        | /"; fi; }
v() { plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist"; }
req() { codesign -d -r- "$1" 2>&1 | grep designated; }
espera() { for _ in $(seq 1 "$2"); do eval "$1" && return 0; sleep 1; done; return 1; }
publicar() { cp "$W/$1.zip" "$W/pub.zip"; S=$(shasum -a 256 "$W/pub.zip" | cut -d' ' -f1); [ "${2:-}" = ruim ] && S=$(printf '0%.0s' $(seq 64)); printf '{"tag_name":"v1.0.%s","assets":[{"name":"Retrovisor.zip","browser_download_url":"file://%s","digest":"sha256:%s"}]}' "$1" "$W/pub.zip" "$S" > "$W/f.json"; }
bloquear() { osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.apple.screenIsLocked", $(), $(), true)' >/dev/null; }
for n in 1 2 3 4; do SWIFT_EXTRA="-D PROVA" VERSION="1.0.$n" BUILD_NUMBER=$n ./scripts/build.sh >"$W/b$n.log" 2>&1 || { tail -30 "$W/b$n.log"; exit 1; }; cp dist/Retrovisor.zip "$W/$n.zip"; cp dist/Retrovisor.pkg "$W/$n.pkg"; done
echo "--- assinatura direta"; rm -f "$LOG"; ditto -x -k "$W/1.zip" "$W/teste"; L1=$(security list-keychains -d user); bash Resources/assinar.sh "$W/teste/Retrovisor.app"; echo "codigo $?"; ok "a lista de chaveiros volta ao que era" '[ "$(security list-keychains -d user)" = "$L1" ]'; cat "$LOG"
codesign -dvv "$W/teste/Retrovisor.app" 2>&1 | grep -E "Authority|Signature"
codesign --verify --strict "$W/teste/Retrovisor.app" || { echo "FALHOU  assinatura"; exit 1; }
rm -rf "$HOME/Library/Application Support/Retrovisor"; rm -f "$LOG"; defaults write $ID provaFonte "file://$W/f.json"; publicar 1
sudo installer -pkg "$W/1.pkg" -target / >/dev/null; open "$A"
ok "a versão instalada recebe a assinatura fixa" 'espera "codesign -dvv $A 2>&1 | grep -q \"Authority=Retrovisor (assinatura local)\"" 60'
ok "reabre depois de assinar" 'espera "pgrep -x Retrovisor >/dev/null && grep -q \"Versão 1.0.1 aberta\" \"$LOG\"" 40'
R1=$(req "$A"); echo "        $R1"
ok "a exigência de identidade usa o certificado fixo" '[[ "$R1" == *"certificate"* ]]'
pkill -x Retrovisor; sleep 1; publicar 2 ruim; open "$A"
ok "arquivo adulterado é recusado" 'espera "grep -q \"não confere com o publicado\" \"$LOG\"" 60 && [ "$(v)" = 1.0.1 ]'
pkill -x Retrovisor; sleep 1; publicar 2; open "$A"
ok "a versão nova é preparada" 'espera "grep -q \"Versão 1.0.2 pronta\" \"$LOG\"" 60'
sleep 4; ok "com miniatura aberta, nada é trocado" '[ "$(v)" = 1.0.1 ] && pgrep -x Retrovisor >/dev/null'
bloquear; ok "com a tela bloqueada, troca e reabre" 'espera "[ \"\$(v)\" = 1.0.2 ] && grep -q \"Versão 1.0.2 aberta\" \"$LOG\"" 60'
ok "a identidade continua a mesma" '[ "$(req "$A")" = "$R1" ]'
publicar 3; pkill -x Retrovisor; sleep 1; open "$A"; espera "grep -q 'Versão 1.0.3 pronta' '$LOG'" 60; (osascript -e 'tell application id "br.com.ginoterentim.retrovisor" to quit' & q=$!; sleep 15; kill $q 2>/dev/null) || true
ok "ao sair, troca e fica fechado" 'espera "[ \"\$(v)\" = 1.0.3 ]" 40 && sleep 2 && ! pgrep -x Retrovisor >/dev/null'
publicar 4; open "$A"; espera "grep -q 'Versão 1.0.4 pronta' '$LOG'" 60; pkill -9 -x Retrovisor; sleep 1; open "$A"
ok "ao abrir, aplica a versão preparada" 'espera "[ \"\$(v)\" = 1.0.4 ] && grep -q \"Versão 1.0.4 aberta\" \"$LOG\"" 60'
ok "identidade igual após três versões" '[ "$(req "$A")" = "$R1" ]'
pkill -x Retrovisor; sudo installer -pkg "$W/4.pkg" -target / | tail -2; sleep 3
echo "        depois do pacote: versão $(v), aberto: $(pgrep -x Retrovisor || echo não), pasta de $(stat -f %Su "$A")"
pgrep -x Retrovisor >/dev/null || open "$A"
ok "reinstalar pelo pacote mantém a identidade" 'espera "[ \"\$(req $A)\" = \"\$R1\" ]" 60'
ok "sem sobras na pasta Aplicativos" '! ls -d /Applications/.Retrovisor-* 2>/dev/null'
echo "--- registro"; cat "$LOG"; pkill -x Retrovisor; exit $F
