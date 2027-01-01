#! /bin/bash
n=0
script_dir=$(cd -- "$(dirname -- "$BASH_SOURCE")" && pwd) || exit 1

lab="$HOME/.local/share/stream-lab"

function lab_nginx(){
	nginx -p "$lab/" -e stderr -c "$1" "${@:2}"
}

# Only replace a private, user-owned lab configuration.
function nginx_config()(
	umask 077
	local target="$lab/nginx.conf" template=${1:-"$script_dir/configure.txt"}
	local candidate backup before
	[[ $EUID != 0 && $lab == /* && ! -L $lab && -O $lab ]] || return 1
	[[ $(stat -c %a "$lab") == 700 ]] || return 1
	[[ -f $target && -O $target && ! -L $target ]] || return 1
	[[ -f $template && -s $template && ! -L $template ]] || return 1
	mkdir "$lab/.config-lock" || return 1
	trap 'rmdir "$lab/.config-lock"' EXIT
	before=$(stat -c '%d:%i:%z' "$target") || return 1
	candidate=$(mktemp "$target.new.XXXXXX") || return 1
	trap 'rm -f -- "$candidate"; rmdir "$lab/.config-lock"' EXIT
	if [[ $template == "$target".bak.* ]]; then
		[[ $template =~ /nginx\.conf\.bak\.[a-zA-Z0-9]{6}$ && -O $template ]] || return 1
		cp --preserve=mode,ownership,timestamps -- "$template" "$candidate" || return 1
	else
		cat -- "$template" > "$candidate" || return 1
	fi
	lab_nginx "$candidate" -t || return 1
	backup=$(mktemp "$target.bak.XXXXXX") || return 1
	cp --preserve=mode,ownership,timestamps -- "$target" "$backup" || {
		rm -f -- "$backup"
		return 1
	}
	printf 'Backup: %s\n' "$backup"
	[[ $(stat -c '%d:%i:%z' "$target") == "$before" ]] && cmp -s "$target" "$backup" || return 1
	mv -T -- "$candidate" "$target" || return 1
	lab_nginx "$target" -t
)

function server_control(){
	i=0

	while [[ $i != 4 ]]
	do
		echo "1. Run Server  2. Reload Server  3. Stop Server  4. Exit"
		echo "Input: "
		read -r i || break
		if [[ $i == 1 ]]
		then
			lab_nginx "$lab/nginx.conf";
		elif [[ $i == 2 ]]
		then
			lab_nginx "$lab/nginx.conf" -s reload;
		elif [[ $i == 3 ]]
		then
			lab_nginx "$lab/nginx.conf" -s stop;
		elif [[ $i != 4 ]]
		then
			echo "Invalid Input!"
		else
			echo "Bye!"
		fi
	done

}

function stream(){
	echo "Enter the path of the source file : "
	IFS= read -r path || return 1
	echo "Enter the address of the server : "
	IFS= read -r address || return 1
	[[ -f $path && -r $path && $address =~ ^rtmp://127\.0\.0\.1:1935/(live|vod)/[a-zA-Z0-9_-]+$ ]] || return 1
	ffmpeg -re -i "$(realpath -- "$path")" -vcodec copy -c:a aac -b:a 160k -ar 44100 -f flv "$address";

}

function make_vod()(
	local path output dir="$lab/vod"
	echo "Enter the path of the source file : "
	IFS= read -r path || return 1
	echo "Enter the name of the output file : "
	IFS= read -r output || return 1
	[[ -f $path && -r $path && $output =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
	[[ -d $dir && ! -L $dir && -O $dir ]] || return 1
	mkdir "$dir/$output" || return 1
	ffmpeg -n -i "$(realpath -- "$path")" -c:v libx264 -c:a aac -hls_time 2 -hls_list_size 0 "$dir/$output/index.m3u8"
)

[[ "$BASH_SOURCE" == "$0" ]] || return 0
if [[ ${1:-} == --configure ]]; then
	nginx_config "$lab/configure.txt"
	exit $?
elif [[ ${1:-} == --restore ]]; then
	[[ ${2:-} =~ ^nginx\.conf\.bak\.[a-zA-Z0-9]{6}$ ]] || exit 1
	nginx_config "$lab/$2"
	exit $?
fi

while [[ $n != 6 ]]
do
	echo "1. Install (disabled)  2. Control Server  3. Stream  4. Make VOD  5. Uninstall (disabled)  6. Exit"
	echo "Input: "
	read -r n || break
	if [[ $n == 1 || $n == 5 ]]
	then
		echo "Legacy install and removal disabled. See readme.md." >&2
	elif [[ $n == 2 ]]
	then
		server_control
	elif [[ $n == 3 ]]
	then
		stream
	elif [[ $n == 4 ]]
	then
		make_vod
	elif [[ $n != 6 ]]
	then
		echo "Invalid Input!"
	else
		echo "Exiting Program"
	fi
done

