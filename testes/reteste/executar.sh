#!/usr/bin/env bash
# Testes das correções e das funcionalidades novas (reteste).
# Uso (na raiz do repositório):  bash testes/reteste/executar.sh
#   1. API: DEF-14, DEF-17, X-Powered-By, política, exclusão de conta, sessões e HTTPS
#   2. App: DEF-18 (logout) e arredondamento
#   1b. API: paginação das listas (PAG-01 a 08)
#   1c. API: envio repetido não duplica e centavos (ENV-01 a 11)
#   3b. App com rede ruim, parcelas futuras e virada do mês (UI-CONF-01 a 13)
#   1d. API: pago ou em aberto (SIT-01 a 06)
#   3c. Telas: pago ou em aberto (UI-SIT-01 a 04)
#   3d. Telas: lembretes de vencimento (UI-LEM-01 a 04)
#   3e. Telas: saldo de hoje e previsto (UI-PREV-01 a 03)
#   3. Telas reais: excluir conta, política, trocar senha sem cair; paginação (UI-PAG-01/02)
#   4. DEF-10: permissão de Internet no APK de release
#   5. DEF-11 + HTTPS: build Web release falando com a API em HTTPS, no Chrome e no Edge
set -u
AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$AQUI/../.." && pwd)"
EV="$AQUI/evidencias"
TMPD="${TEMP:-/tmp}/finup-reteste"
mkdir -p "$EV" "$TMPD"
date '+%Y-%m-%d %H:%M:%S %z' > "$EV/execucao.txt"

(cd "$AQUI" && node --test --test-reporter=spec verificacoes.test.js conta-https.test.js paginacao.test.js envio-unico.test.js situacao.test.js recorrencias.test.js parcelas.test.js cartoes.test.js relatorios.test.js busca.test.js > "$EV/api-saida.txt" 2>&1)
echo "exit api: $?" >> "$EV/execucao.txt"

(cd "$RAIZ/frontend" && flutter test ../testes/reteste/logout_test.dart -r expanded > "$EV/app-saida.txt" 2>&1)
echo "exit app: $?" >> "$EV/execucao.txt"

node -e 'require("fs").rmSync(process.argv[1], { force: true })' "$TMPD/ui.db"
node "$AQUI/../03-integracao/servidor/servidor.js" "$TMPD/ui.db" 3999 > "$TMPD/api-ui.log" 2>&1 &
PID=$!
for _ in $(seq 1 40); do grep -q PRONTO "$TMPD/api-ui.log" && break; sleep 0.5; done
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/fluxos_novos_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/telas-saida.txt" 2>&1)
echo "exit telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/paginacao_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/paginacao-telas-saida.txt" 2>&1)
echo "exit paginacao-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/situacao_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/situacao-telas-saida.txt" 2>&1)
echo "exit situacao-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/lembretes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/lembretes-telas-saida.txt" 2>&1)
echo "exit lembretes-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/previsao_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/previsao-telas-saida.txt" 2>&1)
echo "exit previsao-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/repeticoes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/repeticoes-telas-saida.txt" 2>&1)
echo "exit repeticoes-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/parcelas_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/parcelas-telas-saida.txt" 2>&1)
echo "exit parcelas-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/cartoes_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/cartoes-telas-saida.txt" 2>&1)
echo "exit cartoes-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/relatorios_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/relatorios-telas-saida.txt" 2>&1)
echo "exit relatorios-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/busca_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/busca-telas-saida.txt" 2>&1)
echo "exit busca-telas: $?" >> "$EV/execucao.txt"
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/atalhos_ui_test.dart --dart-define=API_URL=http://127.0.0.1:3999 \
   --update-goldens -r expanded > "$EV/atalhos-telas-saida.txt" 2>&1)
echo "exit atalhos-telas: $?" >> "$EV/execucao.txt"
# O próprio teste abre na 3998 um proxy que simula a rede ruim e repassa para a API (3999)
(cd "$RAIZ/frontend" && flutter test ../testes/reteste/confianca_saldo_test.dart --dart-define=API_URL=http://127.0.0.1:3998 \
   -r expanded > "$EV/confianca-saldo-saida.txt" 2>&1)
echo "exit confianca-saldo: $?" >> "$EV/execucao.txt"
kill -9 $PID 2>/dev/null

(cd "$RAIZ/frontend" && flutter build apk --release > "$EV/build-apk.txt" 2>&1)
AAPT=$(ls "$LOCALAPPDATA"/Android/sdk/build-tools/*/aapt.exe 2>/dev/null | tail -1)
"$AAPT" dump permissions "$RAIZ/frontend/build/app/outputs/flutter-apk/app-release.apk" > "$EV/apk-release-permissoes.txt"
grep -q "android.permission.INTERNET" "$EV/apk-release-permissoes.txt"; echo "exit apk-internet: $?" >> "$EV/execucao.txt"

(cd "$RAIZ/frontend" && flutter build web --release --dart-define=API_URL=https://127.0.0.1:3443 > "$EV/build-web.txt" 2>&1)
MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "$TMPD/key.pem" -out "$TMPD/cert.pem" \
  -subj "/CN=localhost" -addext "subjectAltName=IP:127.0.0.1,DNS:localhost" 2>/dev/null
node -e 'require("fs").rmSync(process.argv[1], { force: true })' "$TMPD/web.db"
node "$AQUI/servidor-https.js" "$TMPD/web.db" 3443 "$TMPD/cert.pem" "$TMPD/key.pem" > "$TMPD/https.log" 2>&1 &
PID=$!
for _ in $(seq 1 40); do grep -q PRONTO "$TMPD/https.log" && break; sleep 0.5; done
NODE_TLS_REJECT_UNAUTHORIZED=0 node "$AQUI/semear-https.js" https://127.0.0.1:3443 > "$TMPD/semear.log" 2>&1
(cd "$RAIZ/frontend/build/web" && python -m http.server 8090 --bind 127.0.0.1 > "$TMPD/web.log" 2>&1) &
WEB=$!
sleep 1
IGNORAR_CERTIFICADO=1 NODE_TLS_REJECT_UNAUTHORIZED=0 node "$AQUI/../06-compatibilidade/servidor/navegadores.js" \
  http://127.0.0.1:8090/ https://127.0.0.1:3443 "$EV/web" > "$EV/web-saida.txt" 2>&1
echo "exit web: $?" >> "$EV/execucao.txt"
kill $WEB $PID 2>/dev/null
pid=$(netstat -ano | grep "127.0.0.1:8090 .*LISTEN" | awk '{print $5}' | head -1); [ -n "$pid" ] && taskkill //PID "$pid" //F > /dev/null
cat "$EV/execucao.txt"
