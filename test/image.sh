#!/bin/bash
# Tries an image, with events that are made up: signing in, pages, a save, a PDF, a WebSocket, and what's in it.
#   [BUILD=...] test/image.sh IMAGE [DATABASE]     BUILD is what the image was given as that; with podman or docker; without showcase, bin/invent can't make an event up, so give it one that it made
cd "$(dirname "$0")/.." || exit 1
image=${1:?usage: test/image.sh IMAGE}; port=${IMAGE_PORT:-18432}; tool=${CONTAINERS:-$(command -v podman || command -v docker)}; bad=0
work=$(mktemp -d); id=; trap '[ -z "$id" ] || "$tool" rm -f "$id" >/dev/null 2>&1; rm -rf "$work"' EXIT
is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else bad=1; echo "FAIL $1: $2 (wanted $3)"; fi; }
if [ -n "$2" ]; then cp "$2" "$work/2027-raleigh.sqlite3" || exit 1
else bin/invent "$work" >"$work/list" && mv "$(head -1 "$work/list")" "$work/2027-raleigh.sqlite3" || exit 1; fi
line=$(htpasswd -nbB ann hush | head -1)
sqlite3 "$work/index.sqlite3" "CREATE TABLE users (id integer, userid varchar, password varchar, sites varchar); INSERT INTO users VALUES (1, 'ann', '$line', 'index,Raleigh');
  CREATE TABLE locations (id integer, key varchar, name varchar, logo varchar, locale varchar, user_id integer, sisters varchar, trust_level integer, latitude float, longitude float, region varchar);
  INSERT INTO locations (id, key, name, locale, latitude, longitude) VALUES (1, 'raleigh', 'Raleigh', 'en_US', 35.8, -78.6);
  CREATE TABLE showcases (id integer, year integer, key varchar, name varchar, location_id integer, \"order\" integer, date varchar);
  INSERT INTO showcases VALUES (1, 2027, 'showcase', 'Showcase', 1, 1, '2027-01-30');"
chmod -R a+rX "$work"
id=$("$tool" run -d --init -p "127.0.0.1:$port:3000" -v "$work:/events:ro" -e EVENTS_FROM=/events -e RAILS_DB_VOLUME=/tmp/events "$image") || exit 1
for i in $(seq 100); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done
at=http://127.0.0.1:$port/2027/raleigh; me=(-u ann:hush -H "X-Forwarded-For: 192.0.2.1")
code() { curl -s -o "$work/out" -w '%{http_code}' "$@"; }
is "asks who's there" "$(code -H 'X-Forwarded-For: 192.0.2.1' "$at/people")" 401
is "lets them in" "$(code "${me[@]}" "$at/people")" 200
is "says it's a trial" "$(grep -c 'never reaches the real event' "$work/out")" 1
css=$(grep -o '/assets/[^"]*\.css' "$work/out" | head -1); is "has the stylesheet" "$(code "http://127.0.0.1:$port$css")" 200
is "scoring without a network" "$(code "${me[@]}" "$at/offline/worker.js")$(code "${me[@]}" "$at/offline/sqlite3.wasm")" 200200
is "has a demo, for anyone" "$(code -H 'X-Forwarded-For: 192.0.2.1' "http://127.0.0.1:$port/demo/")$(grep -c 'visible to everyone' "$work/out")" 2001
is "saves" "$(code "${me[@]}" --data-urlencode 'studio[name]=Whirligig Hall' "$at/studios")$(curl -s "${me[@]}" "$at/studios" | grep -c 'Whirligig Hall' | sed 's/[1-9].*/ kept/')" "302 kept"
is "makes a PDF" "$(code "${me[@]}" "$at/people/back-numbers.pdf") $(head -c 4 "$work/out")" "200 %PDF"
is "live updates" "$(curl -s -m 3 -o /dev/null -w '%{http_code}' "${me[@]}" -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Protocol: actioncable-v1-json' "$at/cable")" 101
# That there's no such bucket is only known from a connection that worked.
is "fetches over https" "$("$tool" run --rm --init -e EVENTS_FROM=cloud -e BUCKET_NAME=moon-river-none -e AWS_ACCESS_KEY_ID=none -e AWS_SECRET_ACCESS_KEY=none "$image" 2>&1 | grep -c 'no such bucket')" 1
build=$("$tool" logs "$id" 2>&1 | grep -o '"build":"[^"]*"' | sort -u | cut -d'"' -f4)
is "its log says what it was built from" "$build" "${BUILD:-$build}"; echo "     built from: ${build:-nothing that it says}"; [ -n "$build" ] || bad=1
is "isn't root, and has its disk" "$("$tool" exec "$id" sh -c 'for p in /proc/[0-9]*; do [ "$(cat $p/comm)" != moon-river ] || stat -c %U $p; done; stat -c %U /tmp/events' | xargs)" "moon moon"
is "has no event, or source" "$("$tool" exec "$id" sh -c 'find /app -name "*.sqlite3*" -o -name "*.mbt" -o -name "*.yml" | wc -l' | tr -d ' ')" 0
"$tool" exec "$id" sh -c 'grep -h VmHWM /proc/[0-9]*/status | sort -k2 -n | tail -1' | sed 's/VmHWM:/memory at most:/'
echo "size, compressed: $("$tool" save "$image" | gzip -6 | wc -c | tr -d ' ') bytes"
[ $bad = 0 ] && echo "all passed"; exit $bad
