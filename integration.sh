#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $EUID != 0 ]]
HOME=$(mktemp -d)
export PATH="$RUNNER_TEMP/dist/usr/sbin:$PATH"
source ./livestream.sh
trap 'if [[ -s $lab/nginx.pid ]]; then lab_nginx "$lab/nginx.conf" -s stop; fi; rm -rf -- "$HOME"' EXIT
umask 077
mkdir -p "$lab"/{tmp,vod}
cp "$RUNNER_TEMP/dist/etc/nginx/mime.types" "$lab/"
sed -e "s|/usr/lib/nginx|$RUNNER_TEMP/dist/usr/lib/nginx|" \
    -e "s|/LAB/|$lab/|g" configure.txt > "$lab/configure.txt"
printf 'events {}\nerror_log stderr;\npid nginx.pid;\n' > "$lab/original"
cp "$lab/original" "$lab/nginx.conf"
chmod 640 "$lab/nginx.conf"
ln -s "$lab/original" "$lab/link"
if nginx_config "$lab/link"; then exit 1; fi
backup=$(bash livestream.sh --configure)
[[ $(stat -c %a "$lab/nginx.conf") == 600 ]]
lab_nginx "$lab/nginx.conf"
ffmpeg -loglevel error -f lavfi -i testsrc2=size=320x180:rate=15 -f lavfi -i sine=frequency=440 \
  -t 18 -c:v libx264 -preset ultrafast -g 15 -c:a aac "$lab/source.mp4"
publish() { stream <<< "$lab/source.mp4"$'\n'"rtmp://127.0.0.1:1935/$1/test"; }
decode() {
  timeout 25 ffmpeg -v error -xerror -i "$1" -map 0:v:0 -frames:v 5 -f framemd5 - > "$lab/frames"
  grep -q '^0,' "$lab/frames"
  echo "Decoded $1"
}
publish vod >"$lab/vod.log" 2>&1 &
vod_pid=$!
publish live >"$lab/live.log" 2>&1 &
live_pid=$!
sleep 2
decode rtmp://127.0.0.1:1935/live/test
http=http://127.0.0.1:8080/vod
curl -fsS --retry 12 --retry-all-errors --retry-delay 1 "$http/test.m3u8" -o "$lab/list"
cat "$lab/list"
segment=$(grep -m1 '\.ts$' "$lab/list")
curl -fsS "$http/$segment" -o "$lab/sample.ts"
decode "$lab/sample.ts"
decode "$http/test.m3u8"
wait "$vod_pid"
wait "$live_pid"
make_vod <<< "$lab/source.mp4"$'\nclip'
decode "$http/clip/index.m3u8"
lab_nginx "$lab/nginx.conf" -s quit
for i in {1..30}; do [[ -e $lab/nginx.pid ]] || break; sleep .2; done
[[ ! -e $lab/nginx.pid ]]
bash livestream.sh --restore "${backup##*/}"
cmp "$lab/original" "$lab/nginx.conf"
[[ $(stat -c %a "$lab/nginx.conf") == 640 ]]
echo 'Restored original configuration and mode'
