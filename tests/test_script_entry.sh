#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:$PATH" TERM=xterm KJ_CACHE_DIR="$tmp/cache"
mkdir -p "$HOME" "$tmp/bin" "$tmp/local" "$tmp/work" "$tmp/cache"
cd "$tmp/work"
entry="$tmp/local/k"
script="$HOME/kejilion.sh"
cp -a "$root/lib" "$HOME/lib"
sed -e "s|/usr/local/bin/|$tmp/local/|g; s|/usr/bin/k|$tmp/bin/k|g" \
	-e 's/(( EUID == 0 ))/(( 1 ))/g; s/^ENABLE_STATS="true"$/ENABLE_STATS="false"/; s/\[ "$EUID" -ne 0 \]/false/g' \
	"$root/kejilion.sh" > "$script"
printf 'exit 89\n' > kejilion.sh
printf 'alias k=old\nalias keep=true\n' > "$HOME/.bashrc"
cat > "$tmp/bin/curl" <<'EOF'
#!/bin/bash
set -eu
url="${!#}"
case "$url" in
	https://ipinfo.io/country) echo CN; exit 0 ;;
	*/kejilion_sh_log.txt) exit 0 ;;
	*/lib/*.sh)
		[[ -n ${SERVE_LIB_DIR:-} ]] || exit 22
		out=""
		while (( $# > 0 )); do
			if [[ $1 == -o ]]; then out="$2"; shift 2; else shift; fi
		done
		cp -- "$SERVE_LIB_DIR/${url##*/}" "$out"
		exit 0
		;;
esac
[[ $1 == -fsS && $4 == -o ]] || exit 99
echo "$6" > "$HOME/url"
cp -- "$HOME/download" "$5"
EOF
chmod +x "$tmp/bin/curl"

# Start from a directory containing an unrelated script, just like the public launcher.
bash "$script" --help <<<y > "$tmp/help"
cmp "$script" "$entry"
[[ -x $entry && ! -L $entry && $(readlink "$tmp/bin/k") == "$entry" ]]
[[ $(cat "$HOME/.bashrc") == 'alias keep=true' ]]
grep -Fxq 'permission_granted="true"' "$entry"
# Local install populates the content-addressed module cache so removing $HOME/lib stays 100% offline-capable.
rm -rf -- "$HOME/lib"
[[ $(ls "$tmp/cache"/*.sh | wc -l) -ge 21 ]]
ln -s "$entry" "$tmp/bin/shortcut"
before=$(stat -c '%i:%y' "$entry" "$script" "$HOME/.bashrc")
"$tmp/bin/shortcut" -h > "$tmp/quick"
grep -Fq 'k app kpanel' "$tmp/quick"
timeout 5 "$entry" <<<0 > "$tmp/menu"
grep -Fq 'KPanel Web管理面板' "$tmp/menu"
timeout 5 "$entry" </dev/null > /dev/null
[[ $before == "$(stat -c '%i:%y' "$entry" "$script" "$HOME/.bashrc")" ]]

# Old cron jobs may leave only the backup with the accepted license and opt-out.
for region in CN V6; do
	sed "s/^canshu=\".*\"$/canshu=\"$region\"/" "$script" > "$script.bak"
	chmod 700 "$script.bak"
	sed -i -e 's/^canshu=".*"$/canshu="default"/' -e 's/^permission_granted="true"$/permission_granted="false"/' \
		-e 's/^ENABLE_STATS="false"$/ENABLE_STATS="true"/' "$entry" "$script"
	timeout 5 "$entry" --help </dev/null > "$tmp/migrated"
	grep -Fq 'k app kpanel' "$tmp/migrated"
	cmp "$script.bak" "$entry"
	cmp "$script" "$entry"
done
rm -- "$script.bak"

mkdir -p "$HOME/apps/.git"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/git"
chmod +x "$tmp/bin/git"
printf 'echo kpanel-entered\n' > "$HOME/apps/kpanel.conf"
timeout 5 "$entry" <<< $'17\n0' > "$tmp/menu"
grep -Fxq kpanel-entered "$tmp/menu"
[[ $(grep -Fc 'KPanel Web管理面板' "$tmp/menu") == 2 ]]

cat > "$tmp/bin/crontab" <<'EOF'
#!/bin/bash
if [[ $1 == -l ]]; then
	[[ -z ${DENY_READ:-} ]] || exit 1
	cat "$HOME/jobs"
else
	cp -- "$1" "$HOME/jobs"
fi
EOF
chmod +x "$tmp/bin/crontab"
echo '1 1 * * * bash ~/kejilion.sh backup' > "$HOME/jobs"
cp "$HOME/jobs" "$tmp/other"
echo '2 2 * * * bash -c "tmp=$(mktemp ~/kejilion_tmp.XXXXXX) && curl https://raw.githubusercontent.com/kejilion/sh/main/kejilion.sh"' >> "$HOME/jobs"
timeout 5 "$entry" <<< $'00\n2\nx0\n0' >/dev/null
[[ $(wc -l < "$HOME/jobs") == 2 ]]
grep -Fq -- '--kejilion-auto-update CN # kejilion.sh' "$HOME/jobs"
cp "$HOME/jobs" "$tmp/all"
DENY_READ=1 timeout 5 "$entry" <<< $'00\n3\nx0' >/dev/null 2>&1
cmp "$tmp/all" "$HOME/jobs"
timeout 5 "$entry" <<< $'00\n3\nx0\n0' >/dev/null
cmp "$tmp/other" "$HOME/jobs"

sed -i 's/^ENABLE_STATS="false"$/ENABLE_STATS="true"/' "$entry" "$script"
timeout 5 "$entry" <<< $'13\n100\n2\n0\nx0\n0' > "$tmp/privacy"
grep -Fq '已关闭采集' "$tmp/privacy"
grep -Fxq 'ENABLE_STATS="false"' "$entry"
cmp "$entry" "$script"

# A partially downloaded library may parse successfully but have no CLI dispatcher.
cp "$script" "$tmp/original"
sed '/^# Versioned shared backup adapter/,$d' "$script" > "$HOME/download"
bash -n "$HOME/download"
if "$entry" --kejilion-auto-update CN; then exit 1; fi
cmp "$tmp/original" "$script"
cmp "$tmp/original" "$entry"
[[ ! -e $script.bak ]]

for region in CN V6 default; do
	sed -e 's/^canshu=".*"$/canshu="default"/' -e 's/^permission_granted="true"$/permission_granted="false"/' \
		-e 's/^ENABLE_STATS="false"$/ENABLE_STATS="true"/' "$script" > "$HOME/download"
	cp "$script" "$tmp/original"
	"$entry" --kejilion-auto-update "$region"
	cmp "$script.bak" "$tmp/original"
	cmp "$script" "$entry"
	grep -Fxq "canshu=\"$region\"" "$entry"
	grep -Fxq 'permission_granted="true"' "$entry"
	grep -Fxq 'ENABLE_STATS="false"' "$entry"
	case "$region" in
		CN) grep -Fxq 'https://gh.kejilion.pro/raw.githubusercontent.com/kejilion/sh/main/cn/kejilion.sh' "$HOME/url" ;;
		V6) grep -Fxq 'https://gh.kejilion.pro/raw.githubusercontent.com/kejilion/sh/main/kejilion.sh' "$HOME/url" ;;
		default) grep -Fxq 'https://raw.githubusercontent.com/kejilion/sh/main/kejilion.sh' "$HOME/url" ;;
	esac
done

cat > "$tmp/bin/mv" <<'EOF'
#!/bin/bash
[[ ${!#} != "${HOME%/*}/local/k" ]] || exit 1
exec /bin/mv "$@"
EOF
chmod +x "$tmp/bin/mv"
cp "$script" "$tmp/original"
if "$entry" --kejilion-auto-update V6; then exit 1; fi
cmp "$tmp/original" "$script"
cmp "$tmp/original" "$entry"

source <(sed -nE '/^(get_public_ip|get_local_ip|ip_address)\(\) \{$/,/^\}$/p' "$script")
curl() {
	[[ $* == *--max-time* && $* == *--max-filesize* ]] || exit 1
	case "${!#}" in
		https://ipinfo.io/ip) printf 192.0.2.1 ;;
		https://ipinfo.io/org) printf '%s\n' "$org" ;;
		https://v6.ipinfo.io/ip) printf '2001:db8::1\n' ;;
	esac
}
ip() { echo '8.8.8.8 dev eth0 src 10.0.0.2'; }
org='Example ISP' ip_address
[[ $ipv4_address == 192.0.2.1 && $ipv6_address == 2001:db8::1 ]]
org='ChinaNet' ip_address
[[ $ipv4_address == 10.0.0.2 ]]
curl() { return 28; }
ip_address
[[ -z $public_ip && -z $ipv4_address && -z $ipv6_address && -z $isp_info ]]

# Verify SHA-256 tamper rejection and online self-healing cache recovery for missing modules.
rm -f -- "$tmp/bin/mv"
rm -rf -- "$tmp/cache" && mkdir -p "$tmp/cache"
# Tampered module must be rejected even when placed at the expected cache path.
tamper_hash=$(sha256sum < "$root/lib/kpanel_common.sh"); tamper_hash=${tamper_hash%% *}
printf '#!/bin/bash\necho TAMPERED\n' > "$tmp/cache/kpanel_common.${tamper_hash:0:12}.sh"
chmod 644 "$tmp/cache/kpanel_common.${tamper_hash:0:12}.sh"
if KJ_NETWORK_OPERATIONS_NONINTERACTIVE=1 "$entry" kpanel network-operations port-usage list > "$tmp/tamper.out" 2>&1; then
	exit 1
fi
! grep -Fq TAMPERED "$tmp/tamper.out"
# Online self-healing recovers missing/tampered modules when curl serves verified bytes, then caches them offline.
SERVE_LIB_DIR="$root/lib" "$entry" --kejilion-sync-modules default
[[ $(ls "$tmp/cache"/*.sh | wc -l) -ge 21 ]]
# Subsequent offline execution works without SERVE_LIB_DIR.
timeout 5 "$entry" <<< $'17\n0' > "$tmp/offline-after-sync"
grep -Fxq kpanel-entered "$tmp/offline-after-sync"
echo 'script entry, network and update checks passed'
