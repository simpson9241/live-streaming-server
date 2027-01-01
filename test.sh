#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
bash -n livestream.sh
source ./livestream.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
target="$tmp/nginx.conf"
printf 'original\n' > "$target"
cp "$target" "$tmp/original"
printf 'fixture\n' > "$tmp/template"

# Never call sudo, nginx or ffmpeg. Use only fixture paths.
sudo() {
	case "$1" in
		nginx) [[ $2 == -t && $3 == -c && $4 == "$tmp"/nginx.conf.new.* ]] &&
			[[ ${fail:-} != validation ]] && cmp "$4" "$tmp/template" ;;
		cp|mv|test|mktemp|install|rm)
			[[ ${fail:-} != "$1" ]] && command "$@" ;;
		*) return 1 ;;
	esac
}
for fail in validation cp mv; do
	if nginx_config "$target" "$tmp/template"; then exit 1; fi
	cmp "$tmp/original" "$target"
	if compgen -G "$target.new.*" >/dev/null; then exit 1; fi
done
unset fail
if nginx_config "$target" "$tmp/missing"; then exit 1; fi
cmp "$tmp/original" "$target"
backup=$(nginx_config "$target" "$tmp/template")
cmp "$tmp/original" "${backup#Backup: }"
cmp "$target" "$tmp/template"
nginx_config "$target" "$target"
cmp "$target" "$tmp/template"

ffmpeg() { printf '%s\n' "$@" > "$tmp/args"; }
stream <<< $'a b.mp4\nrtmp://127.0.0.1/live/test'
grep -Fxq 'a b.mp4' "$tmp/args"
grep -Fxq 'rtmp://127.0.0.1/live/test' "$tmp/args"
make_vod <<< $'example\na b.mp4\nclip one'
grep -Fxq '/home/example/vod/clip one.m3u8' "$tmp/args"
if make_vod <<< $'example\na.mp4\n../bad'; then exit 1; fi
bash livestream.sh <<< $'x\n2\n4\n6' | grep -F 'Exiting'
echo PASS
