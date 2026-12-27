#!/bin/zsh -f
# Requires macOS 13 or newer. No web server or network listener.
emulate -L zsh
setopt ERR_EXIT NO_UNSET PIPE_FAIL
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
label=io.github.ljtdsjtw.plash-bing
base="$HOME/Library/Application Support/$label"
site="$base/Site"
agent="$HOME/Library/LaunchAgents/$label.plist"
program="$base/Wallpaper.command"
src=${0:A:h}
domain="gui/$UID"
mode=${1:-update}
die() { print -u2 -r -- "$1"; exit 1; }

case "$mode" in
	update|due|enable|disable|status) ;;
	*) print -u2 '用法：Wallpaper.command [update | enable | disable | status]'; exit 64 ;;
esac

owned_agent() {
	[[ -f "$agent" && ! -L "$agent" ]] &&
		[[ $(plutil -extract Label raw -o - "$agent") == "$label" &&
		   $(plutil -extract ProgramArguments.2 raw -o - "$agent") == "$program" ]]
}

active() { /bin/launchctl print "$domain/$label" >/dev/null 2>&1; }

if [[ "$mode" == status ]]; then
	print -r -- "$site"
	if owned_agent && active; then print '自动更新已开启'; else print '自动更新未开启'; fi
	exit 0
fi

[[ -n "$HOME" && "$HOME" == /* && ! -L "$base" && ! -L "$site" ]] || die '请检查壁纸目录'
if [[ "$mode" == disable && ! -e "$agent" && ! -L "$agent" ]]; then
	print '自动更新未开启'
	exit 0
fi
mkdir -p "$base"
[[ -O "$base" && ! -L "$base/update.lock" ]] || die '无法写入壁纸目录'
zmodload zsh/system
: >> "$base/update.lock"
integer lockFD
if ! zsystem flock -t 0 -f lockFD "$base/update.lock" 2>/dev/null; then
	[[ "$mode" == due ]] && exit 0
	die '壁纸正在更新，请稍后再试'
fi
if [[ "$mode" == disable ]]; then
	owned_agent || die '请检查同名的登录项'
	if active; then /bin/launchctl bootout "$domain/$label"; fi
	rm "$agent"
	print '已关闭自动更新，保留本地壁纸'
	exit 0
fi

mkdir -p "$site"
[[ -O "$site" ]] || die '请检查壁纸目录'
for target in "$program" "$base/index.html" "$site/index.html" "$site/frames.css" "$base/checked"; do
	[[ ! -L "$target" && ( ! -e "$target" || -f "$target" ) ]] || die "请检查 $target"
done
tmp=$(mktemp -d "$base/.update.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT TERM HUP

# Replacements stay on the same filesystem. Keep the folder itself stable
# because the desktop app retains access to the folder selected by its user.
copy_if_changed() {
	if [[ ! -f "$2" ]] || ! cmp -s "$1" "$2"; then
		cp "$1" "$tmp/item"
		mv -f "$tmp/item" "$2"
	fi
}

if [[ "$mode" == enable ]]; then
	if [[ -e "$agent" || -L "$agent" ]]; then
		owned_agent || die '请检查同名的登录项'
	elif active; then
		die '同名的后台任务已在运行'
	fi
	copy_if_changed "${0:A}" "$program"
	copy_if_changed "$src/index.html" "$base/index.html"
	mkdir -p "${agent:h}"
	plist="$tmp/agent.plist"
	plutil -create xml1 "$plist"
	plutil -insert Label -string "$label" "$plist"
	plutil -insert ProgramArguments -array "$plist"
	plutil -insert ProgramArguments.0 -string /bin/zsh "$plist"
	plutil -insert ProgramArguments.1 -string -f "$plist"
	plutil -insert ProgramArguments.2 -string "$program" "$plist"
	plutil -insert ProgramArguments.3 -string due "$plist"
	plutil -insert RunAtLoad -bool true "$plist"
	plutil -insert StartInterval -integer 900 "$plist"
	plutil -insert ProcessType -string Background "$plist"
	plutil -lint -s "$plist"
	if ! active; then
		if [[ -f "$agent" ]]; then cp "$agent" "$tmp/prior.plist"; fi
		mv -f "$plist" "$agent"
		if ! /bin/launchctl bootstrap "$domain" "$agent"; then
			if [[ -f "$tmp/prior.plist" ]]; then mv -f "$tmp/prior.plist" "$agent"; else rm "$agent"; fi
			die '自动更新未开启'
		fi
	fi
	print '已开启自动更新'
fi

copy_if_changed "$src/index.html" "$site/index.html"
if [[ ! -f "$site/frames.css" ]]; then
	print -r -- ':root { --current: none; --backup: none; }' > "$tmp/empty"
	mv "$tmp/empty" "$site/frames.css"
fi
if [[ "$mode" != due ]]; then
	print '在 Plash 中选择 Local Website…，按 ⌘⇧G，粘贴这个目录'
	print -r -- "$site"
fi

valid_id() { [[ "$1" =~ '^[0-9a-f]{64}$' ]]; }
file_hash() { /usr/bin/shasum -a 256 < "$1" | cut -d ' ' -f 1; }
intact() {
	valid_id "$1" && [[ -f "$site/$1.jpg" && ! -L "$site/$1.jpg" ]] &&
		[[ "$(file_hash "$site/$1.jpg")" == "$1" ]]
}

urlID=none
current=none
backup=none
if IFS=' ' read -r begin key first second end < "$site/frames.css"; then
	if [[ "$begin" == '/*' && "$end" == '*/' ]] && valid_id "$key" && valid_id "$first"; then
		urlID="$key"
		current="$first"
		if valid_id "$second"; then backup="$second"; fi
	fi
fi
if [[ "$mode" == due && -f "$base/checked" && -f "$site/$current.jpg" ]]; then
	now=$(date +%s)
	checked=$(stat -f %m "$base/checked")
	if (( now >= checked && now - checked < 21600 )); then exit 0; fi
fi

fetch() {
	local code
	code=$(/usr/bin/curl -q -fsS --proto '=https' --connect-timeout 8 --max-time 25 \
		--max-filesize "$3" -o "$2" -w '%{http_code}' "$1") || return 1
	[[ "$code" == 200 && -f "$2" && $(stat -f %z "$2") -le "$3" ]]
}

fetch 'https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=1' "$tmp/day.json" 524288 ||
	die '暂时无法读取今日壁纸'
photo=$(plutil -extract images.0.url raw -expect string -o - "$tmp/day.json") ||
	die '今日图片地址缺失'
[[ "$photo" =~ '^/th\?id=[a-zA-Z0-9_.%&=+-]+$' && ${#photo} -le 2048 ]] ||
	die '图片地址格式异常'
key=$(print -rn -- "$photo" | /usr/bin/shasum -a 256 | cut -d ' ' -f 1)
if [[ "$key" == "$urlID" ]] && intact "$current"; then
	touch "$base/checked"
	[[ "$mode" == due ]] || print '已是今日壁纸'
	exit 0
fi

fetch "https://www.bing.com$photo" "$tmp/photo.jpg" 16777216 || die '暂时无法下载今日壁纸'
# ImageIO can render a partial JPEG successfully. Require a complete stream too.
[[ $(tail -c 2 "$tmp/photo.jpg" | od -An -tx1 | tr -d '[:space:]') == ffd9 ]] ||
	die '今日壁纸文件不完整'
if ! /usr/bin/osascript -l JavaScript - "$tmp/photo.jpg" <<'JS'
ObjC.import('Foundation');
ObjC.import('ImageIO');
ObjC.import('CoreGraphics');

function run(args) {
	const src = $.CGImageSourceCreateWithURL($.NSURL.fileURLWithPath(args[0]), null);
	if (Number($.CGImageSourceGetCount(src)) !== 1) throw Error('Invalid image');
	const format = ObjC.unwrap(ObjC.castRefToObject($.CGImageSourceGetType(src)));
	if (format !== 'public.jpeg') throw Error('Expected JPEG');
	const props = ObjC.deepUnwrap(ObjC.castRefToObject($.CGImageSourceCopyPropertiesAtIndex(src, 0, null)));
	const w = Number(props.PixelWidth);
	const h = Number(props.PixelHeight);
	if (!(w > 0 && h > 0 && w * h <= 40000000)) throw Error('Invalid dimensions');
	const options = $.NSMutableDictionary.alloc.init;
	options.setObjectForKey($(true), $.kCGImageSourceShouldCacheImmediately);
	const image = $.CGImageSourceCreateImageAtIndex(src, 0, options);
	if (Number($.CGImageGetWidth(image)) !== w || Number($.CGImageGetHeight(image)) !== h
		|| Number($.CGImageSourceGetStatusAtIndex(src, 0)) !== 0) throw Error('Incomplete image');
}
JS
then
	die '今日壁纸解码失败'
fi
next=$(file_hash "$tmp/photo.jpg")
valid_id "$next" || die '无法校验图片'
[[ ! -L "$site/$next.jpg" && ( ! -e "$site/$next.jpg" || -f "$site/$next.jpg" ) ]] ||
	die '请检查本地图片'
prior=none
if [[ "$current" != "$next" ]] && intact "$current"; then
	prior="$current"
elif [[ "$backup" != "$next" ]] && intact "$backup"; then
	prior="$backup"
fi
if ! intact "$next"; then mv -f "$tmp/photo.jpg" "$site/$next.jpg"; fi
{
	print -r -- "/* $key $next $prior */"
	print -r -- ":root { --current: p$next; --backup: p$prior; }"
} > "$tmp/frames.css"
mv -f "$tmp/frames.css" "$site/frames.css"
touch "$base/checked"
# Only retire a previous frame named in our own manifest, after committing.
for old in "$current" "$backup"; do
	if [[ "$old" != "$next" && "$old" != "$prior" ]] && valid_id "$old" &&
		[[ -f "$site/$old.jpg" && ! -L "$site/$old.jpg" ]]; then
		rm -f "$site/$old.jpg"
	fi
done
[[ "$mode" == due ]] || print '已更新今日壁纸'
