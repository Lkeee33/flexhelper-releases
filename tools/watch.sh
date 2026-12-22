#!/bin/bash
# Is the Flex Helper server alive? Runs on GitHub, away from the server itself (task 105).
# Speaks up twice only: when the server stops answering and when it is back. The state between runs is the file state/down.
# Telegram: secrets TG_BOT_TOKEN and TG_CHAT_ID of this repository. No secrets - the run turns red once and GitHub e-mails the owner.
set -u
URLS=${WATCH_URLS:-"https://api.flexhelper.pro/health https://flexhelper.duckdns.org/health"}
ROUNDS=${WATCH_ROUNDS:-3}        # tries in a row before calling it down...
PAUSE=${WATCH_PAUSE:-60}         # ...with this many seconds between them: a restart after an update takes less
TG_API=${WATCH_TG_API:-https://api.telegram.org}
export TZ=America/Los_Angeles
mkdir -p state

say() {
  if [ -z "${TG_BOT_TOKEN:-}" ] || [ -z "${TG_CHAT_ID:-}" ]; then echo "::warning::TG_BOT_TOKEN / TG_CHAT_ID are not set"; return 1; fi
  local i
  for i in 1 2 3; do
    curl -fsS -m 20 "$TG_API/bot$TG_BOT_TOKEN/sendMessage" --data-urlencode "chat_id=$TG_CHAT_ID" --data-urlencode "text=$1" -o /dev/null 2>/dev/null && { echo "Telegram: sent"; return 0; }
    sleep 5
  done
  echo "::warning::Telegram did not accept the message - check the two secrets"
  return 1
}

# 0 - at least one address answers {"ok": true}. WHY - what each address said.
check() {
  WHY=""
  local u r code
  for u in $URLS; do
    r=$(curl -sS -m 15 -w '\n%{http_code}' "$u" 2>&1); code=$(echo "$r" | tail -n 1)
    if echo "$r" | grep -q '"ok": *true'; then return 0; fi
    case "$code" in 000|"") code="нет ответа";; *) code="ошибка $code";; esac
    WHY="$WHY
$(echo "$u" | cut -d/ -f3) — $code"
  done
  return 1
}

if [ "${TEST:-}" = "true" ]; then
  if check; then S="Сервер сейчас отвечает."; else S="Сервер сейчас НЕ отвечает:$WHY"; fi
  say "👁 Сторож включён: проверяю сервер Flex Helper снаружи каждые несколько минут. $S" || exit 1
  exit 0
fi

up=no
for i in $(seq 1 "$ROUNDS"); do
  if check; then up=yes; break; fi
  echo "try $i:$WHY"
  [ "$i" -lt "$ROUNDS" ] && sleep "$PAUSE"
done

if [ "$up" = yes ]; then
  echo "server is up"
  if [ -f state/down ]; then
    since=$(cat state/down)
    say "✅ Сервер Flex Helper снова отвечает. Не отвечал примерно с $(date -d "@$since" '+%H:%M %d.%m') до $(date '+%H:%M %d.%m')."
    rm -f state/down
    echo "changed=1" >> "${GITHUB_OUTPUT:-/dev/null}"
  fi
  exit 0
fi

if [ -f state/down ]; then echo "still down, already reported"; exit 0; fi
date +%s > state/down
echo "changed=1" >> "${GITHUB_OUTPUT:-/dev/null}"
say "🔴 Сервер Flex Helper не отвечает (проверка снаружи, $(date '+%H:%M %d.%m')):$WHY

Бот на телефонах продолжает искать, но подписки, админка и сайт могут не работать. Откройте flexhelper.pro/admin; не открывается — перезагрузите сервер в панели хостинга или напишите Claude." || echo "fail=1" >> "${GITHUB_OUTPUT:-/dev/null}"
