#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
bash -n livestream.sh
source ./livestream.sh
lab=$(mktemp -d)
trap 'rm -rf -- "$lab"' EXIT
chmod 700 "$lab"
if [[ $OSTYPE == msys* ]]; then
	stat() { if [[ $2 == %a ]]; then echo 700; else command stat "$@"; fi; }
fi
target="$lab/nginx.conf"
printf 'original\n' > "$target"
cp "$target" "$lab/original"
printf 'fixture\n' > "$lab/template"
nginx() { [[ $7 == -t && ${fail:-} != validation ]] && cmp "$6" "$lab/template"; }
cp() { [[ ${fail:-} != cp ]] && command cp "$@"; }
mv() { [[ ${fail:-} != mv ]] && command mv "$@"; }
for fail in validation cp mv; do
	if nginx_config "$lab/template"; then exit 1; fi
	cmp "$lab/original" "$target"
	if compgen -G "$target.new.*" >/dev/null; then exit 1; fi
done
unset fail
if nginx_config "$lab/missing"; then exit 1; fi
cmp "$lab/original" "$target"
backup=$(nginx_config "$lab/template")
cmp "$lab/original" "${backup#Backup: }"
cmp "$target" "$lab/template"
nginx_config "$target"
cmp "$target" "$lab/template"
mkdir "$lab/vod"
touch "$lab/a b.mp4"
ffmpeg() { printf '%s\n' "$@" > "$lab/args"; }
stream <<< "$lab/a b.mp4"$'\nrtmp://127.0.0.1:1935/live/test'
grep -Fq 'a b.mp4' "$lab/args"
grep -Fxq 'rtmp://127.0.0.1:1935/live/test' "$lab/args"
make_vod <<< "$lab/a b.mp4"$'\nclip'
grep -Fxq "$lab/vod/clip/index.m3u8" "$lab/args"
for name in ../bad clip; do
	if make_vod <<< "$lab/a b.mp4"$'\n'"$name"; then exit 1; fi
done
bash livestream.sh <<< $'x\n2\n4\n6' | grep -F 'Exiting'
echo PASS
