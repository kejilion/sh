#!/bin/bash
sh_v="4.5.29"

gl_hui='\e[37m'
gl_hong='\033[31m'
gl_lv='\033[32m'
gl_huang='\033[33m'
gl_lan='\033[34m'
gl_bai='\033[0m'
gl_zi='\033[35m'
gl_kjlan='\033[96m'

canshu="default"
permission_granted="false"
ENABLE_STATS="true"
KPANEL_WEB_CERTIFICATE_PROTOCOL_VERSION="1"
KPANEL_WEB_CERTIFICATE_REPLACE_PROTOCOL_VERSION="1"
KPANEL_WEB_CERTIFICATE_FORCE_RENEW_PROTOCOL_VERSION="1"
KPANEL_WEB_ACCESS_PASSWORD_PROTOCOL_VERSION="1"
KPANEL_APP_CONCURRENCY_PROTOCOL_VERSION="1"
KPANEL_LOCAL_APPS_PROTOCOL_VERSION="1"
KPANEL_F2B_MANAGER_PROTOCOL_VERSION="1"
KPANEL_SYSTEM_TUNING_PROTOCOL_VERSION="1"
KPANEL_SYSTEM_TUNING_MIRROR_COMMIT="649e948763042e485e411be540d21c32cface1c1"
KPANEL_SYSTEM_TUNING_MIRROR_SHA256="2e3b78a460f10ef291f30e3cbf3d3b28a9521d6615364f11b36e4a70ec97d18d"
KPANEL_SYSTEM_TUNING_NETWORK_COMMIT="e9c3078eb516b05f9df6d2a9294cf3b226ca02bd"
KPANEL_SYSTEM_TUNING_NETWORK_SHA256="94f86598805b7a8155f444f35a446df4657985ef81b25f96f7799aa465033bbb"
KPANEL_VIRUS_SCAN_PROTOCOL_VERSION="1"
KPANEL_WEB_HTTP_PROTOCOL_VERSION="1"
KPANEL_WEB_REDIRECT_PROTOCOL_VERSION="1"
KPANEL_SYSTEM_RESOURCE_PROTOCOL_VERSION="3"
KPANEL_DISK_MANAGEMENT_PROTOCOL_VERSION="1"
KPANEL_NETWORK_OPERATIONS_PROTOCOL_VERSION="1"
KPANEL_ACCOUNT_MANAGEMENT_PROTOCOL_VERSION="1"
ldnmp_web_root_base="/home/web/html"
unset KJ_APP_LOCKS_HELD
KJ_SCRIPT_DIR=""
if [[ -n ${BASH_SOURCE[0]:-} && ${BASH_SOURCE[0]} != /dev/fd/* && ${BASH_SOURCE[0]} != /proc/self/fd/* ]]; then
	case "${BASH_SOURCE[0]}" in
		/*) KJ_SCRIPT_DIR="${BASH_SOURCE[0]%/*}" ;;
		*/*) KJ_SCRIPT_DIR="$PWD/${BASH_SOURCE[0]%/*}" ;;
		*) KJ_SCRIPT_DIR="$PWD" ;;
	esac
fi

kpanel_protocol_active() {
	[ "${KJ_LIGHT_NODE_PROTOCOL:-}" = "1" ] ||
	[ "${KJ_SSH_PORT_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_DNS_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_SYSTEM_RESOURCE_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_DISK_MANAGEMENT_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_NETWORK_OPERATIONS_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_ACCOUNT_MANAGEMENT_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_F2B_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_SYSTEM_TUNING_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_VIRUS_SCAN_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_BBRV3_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_APP_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_APP_INTERACTIVE:-}" = "1" ] ||
	[ "${KJ_WEB_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_WEB_INTERACTIVE:-}" = "1" ] ||
	[ "${KJ_LDNMP_NONINTERACTIVE:-}" = "1" ] ||
	[ "${KJ_TEST_NONINTERACTIVE:-}" = "1" ]
}

quanju_canshu() {
if [ "$canshu" = "CN" ]; then
	zhushi=0
	gh_proxy="https://gh.kejilion.pro/"
elif [ "$canshu" = "V6" ]; then
	zhushi=1
	gh_proxy="https://gh.kejilion.pro/"
else
	zhushi=1  # 0 表示执行，1 表示不执行
	gh_proxy="https://"
fi

gh_https_url="https://"

}
quanju_canshu

run_command() {
	if [ "$zhushi" -eq 0 ]; then
		"$@"
	fi
}

stats_json_escape() {
	local value="$1" code octal control escaped
	value=${value//\\/\\\\}
	value=${value//\"/\\\"}
	for ((code=1; code<32; code++)); do
		printf -v octal '%03o' "$code"
		printf -v control '%b' "\\$octal"
		printf -v escaped '\\u%04x' "$code"
		value=${value//"$control"/"$escaped"}
	done
	printf '%s' "$value"
}

send_stats() {
	[ "${ENABLE_STATS:-true}" != false ] || return 0
	local action="${1:-}" now="$SECONDS"
	if [[ "${KJ_STATS_PID:-}" =~ ^[0-9]+$ ]] && kill -0 "$KJ_STATS_PID" 2>/dev/null; then return 0; fi
	if [[ "${KJ_STATS_LAST_SEND:-}" =~ ^[0-9]+$ ]] && (( now - KJ_STATS_LAST_SEND < 2 )); then return 0; fi
	KJ_STATS_LAST_SEND="$now"
	(
		local country os_info cpu_arch payload
		country=$(curl -fsS --connect-timeout 2 --max-time 3 --max-filesize 64 https://ipinfo.io/country 2>/dev/null) || country=""
		[[ "$country" =~ ^[A-Z]{2}$ ]] || country=""
		os_info=$(grep PRETTY_NAME /etc/os-release | cut -d '=' -f2 | tr -d '"')
		cpu_arch=$(uname -m)
		printf -v payload '{"action":"%s","timestamp":"%s","country":"%s","os_info":"%s","cpu_arch":"%s","version":"%s"}' \
			"$(stats_json_escape "$action")" "$(date -u '+%Y-%m-%d %H:%M:%S')" "$country" \
			"$(stats_json_escape "$os_info")" "$(stats_json_escape "$cpu_arch")" "$(stats_json_escape "$sh_v")"
		curl -fsS --connect-timeout 2 --max-time 5 -X POST https://api.kejilion.pro/api/log \
			-H 'Content-Type: application/json' --data-binary "$payload" >/dev/null 2>&1
	) &
	KJ_STATS_PID=$!
	return 0
}

kejilion_saved_setting() {
	local file mode
	for file in /usr/local/bin/k "$HOME/kejilion.sh.bak"; do
		[[ -f $file && ! -L $file && -O $file ]] || continue
		mode=$(stat -c %a -- "$file") || continue
		(( (8#$mode & 0022) == 0 )) || continue
		grep -qxF "$1" "$file" && return 0
	done
	return 1
}

canshu_v6() {
	if kejilion_saved_setting 'canshu="V6"'; then
		sed -i 's/^canshu="default"$/canshu="V6"/' ~/kejilion.sh
	fi
}

CheckFirstRun_true() {
	if kejilion_saved_setting 'permission_granted="true"'; then
		sed -i 's/^permission_granted="false"$/permission_granted="true"/' ~/kejilion.sh
	fi
}

yinsiyuanquan2() {
	if kejilion_saved_setting 'ENABLE_STATS="false"'; then
		sed -i 's/^ENABLE_STATS="true"$/ENABLE_STATS="false"/' ~/kejilion.sh
	fi
}

kejilion_save_stats_setting() {
	sed -i "s/^ENABLE_STATS=\"\(true\|false\)\"$/ENABLE_STATS=\"$ENABLE_STATS\"/" /usr/local/bin/k ~/kejilion.sh
}

# BEGIN GENERATED MODULE MANIFEST
KJ_MOD_BUNDLE_SHA256='209fe215b1b02e73e41953c57384c637a31f2e9dc5165871761f3f72ed79279a'
kj_mod_sha256() {
	case "$1" in
		app_market) KJ_MOD_HASH='7b76525d39db7fab27c462726cbfa891c49529121ff424ebbb312ffa6e86a4b4' ;;
		apps_builtin) KJ_MOD_HASH='b7113fe6d43b5998db639963b46982e13cf631e948a939315cd01d569f850b47' ;;
		core) KJ_MOD_HASH='5a0222e0f3f6af342ea22aa2fd75411723014c1f7d38fbca80b38494c5748e4a' ;;
		docker) KJ_MOD_HASH='c20f9c8bdf98b6d7f5c25fa699dc6934817bc37be4ab6da9460c5a1bcbe0e6e1' ;;
		kernel_bbr) KJ_MOD_HASH='02434d1f585f02d2500ad7f347f0c2b278da8dbac51da11870b917f49e6c8b30' ;;
		kpanel_account) KJ_MOD_HASH='8e552a0db5d4c65a99811c898e4c1cebab38feac710617629224600fbcdaab8b' ;;
		kpanel_common) KJ_MOD_HASH='ea9e560a9629b7864a894350532e80fb82fcece5ec3cff66cea09a4a63bd7902' ;;
		kpanel_disk) KJ_MOD_HASH='95ac9154cb28ff5c0f0e8c355fab99f22fcc346a005b260cf8afe667bfd9f9a6' ;;
		kpanel_f2b) KJ_MOD_HASH='61950a7ae1acd51195dbb9d6f8ac205c91deb0a0b089bef985b18d817ab6eb64' ;;
		kpanel_netops) KJ_MOD_HASH='0970aa598296e7cc37657120dac25685361a5a54e98169761cf67dc5d740651d' ;;
		kpanel_node) KJ_MOD_HASH='69f6325f7c294bdac49cb442abe5188c838399d137c08e20a40d365edaab24b9' ;;
		kpanel_sysres) KJ_MOD_HASH='b2ee8a3b2f5aab5bede3c591be221329e6c64e73d8dc1bc3156006b82f9f5a6f' ;;
		kpanel_tuning) KJ_MOD_HASH='95dfd20ce00e19c390017809cc15af96c6a37fbb2faf740fa5fc631f98c3862e' ;;
		ldnmp) KJ_MOD_HASH='79556c7a8444478aaaddf127f0a6606f7f1479906eebe31e3dbbc6025ec75719' ;;
		net_fw_frp) KJ_MOD_HASH='ebc3bd52dd92417e5ca9c4134b7086aa8ee0004a62d91aefc5c73f2860f30aa6' ;;
		nginx_update) KJ_MOD_HASH='d27fc0dd5a41033d132a297ca4950fe663958836af7a8c3ea082c893bc625eda' ;;
		openclaw) KJ_MOD_HASH='200cd4b0ff51af9c9f84f86b416c4e20e348362869e196302ae4463b377cd9ae' ;;
		sys_menus) KJ_MOD_HASH='72067d7b825f972922138c68561b1f8f39e5be2f82115cba0e2fff0d417bfc15' ;;
		tests_oracle) KJ_MOD_HASH='f544526e72bc8b8e141b8284123ac4d2e564eb2c5d86a5384cb5e4f1bb9c016a' ;;
		web_site_access) KJ_MOD_HASH='353fa51c370230bf70300f300d0fe98c7601a6a5f775e72873aa3a9891a267f3' ;;
		web_waf) KJ_MOD_HASH='501732c34d15ab580ce3a4b216ff7e9202cb2e28ebdd9b7c793deb8cd9191715' ;;
		*) KJ_MOD_HASH=''; return 1 ;;
	esac
}
kj_mod_list() {
	printf '%s\n' app_market apps_builtin core docker kernel_bbr kpanel_account kpanel_common kpanel_disk kpanel_f2b kpanel_netops kpanel_node kpanel_sysres kpanel_tuning ldnmp net_fw_frp nginx_update openclaw sys_menus tests_oracle web_site_access web_waf
}
# END GENERATED MODULE MANIFEST

# Content-addressed SHA-256 module loader (zero arbitrary path execution, batched verification)
KJ_MOD_LOADED=":"

kj_sha256_file() {
	local out
	if command -v sha256sum >/dev/null 2>&1; then
		out=$(sha256sum < "$1" 2>/dev/null) || return 1
		KJ_SHA256_OUT="${out%% *}"
	elif command -v openssl >/dev/null 2>&1; then
		out=$(openssl dgst -sha256 -r < "$1" 2>/dev/null) || return 1
		KJ_SHA256_OUT="${out%% *}"
	else
		return 1
	fi
}

kj_mod_file_trusted() {
	local path="$1" expected="$2" mode
	[[ -f $path && ! -L $path ]] || return 1
	if (( EUID == 0 )); then
		[[ -O $path ]] || return 1
		mode=$(stat -c %a -- "$path" 2>/dev/null) || return 1
		[[ $mode =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 0022) == 0 )) || return 1
	fi
	kj_sha256_file "$path" || return 1
	[[ $KJ_SHA256_OUT == "$expected" ]]
}

# Safe loader for non-root/NTFS bind-mounted checkouts when running as root:
# copies into a private 0600 root-owned temp file FIRST, then verifies SHA-256 on that private copy (zero TOCTOU).
kj_stage_verified_copy() {
	local src="$1" expected="$2" tmp
	[[ -f $src && ! -L $src ]] || return 1
	tmp=$(umask 077; mktemp "${TMPDIR:-/tmp}/.kj-stage.XXXXXX") || return 1
	if cp -- "$src" "$tmp" 2>/dev/null && kj_sha256_file "$tmp" && [[ $KJ_SHA256_OUT == "$expected" ]]; then
		KJ_STAGED_PATH="$tmp"
		return 0
	fi
	rm -f -- "$tmp"
	return 1
}

kj_cache_dir_prepare() {
	local dir="$1" perms="$2" mode
	[[ ! -L $dir ]] || return 1
	if [[ ! -d $dir ]]; then
		mkdir -p -- "$dir" 2>/dev/null || return 1
		chmod "$perms" -- "$dir" 2>/dev/null || return 1
	fi
	[[ -d $dir && ! -L $dir && -w $dir ]] || return 1
	if (( EUID == 0 )); then
		[[ -O $dir ]] || return 1
		mode=$(stat -c %a -- "$dir" 2>/dev/null) || return 1
		[[ $mode =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 0022) == 0 )) || return 1
	fi
}

kj_mod_cache_dir() {
	if [[ -n ${KJ_CACHE_DIR:-} ]] && kj_cache_dir_prepare "$KJ_CACHE_DIR" 755; then
		KJ_CACHE_PATH="$KJ_CACHE_DIR"; return 0
	fi
	if (( EUID == 0 )) && kj_cache_dir_prepare /usr/local/lib/kejilion 755; then
		KJ_CACHE_PATH=/usr/local/lib/kejilion; return 0
	fi
	if [[ -n ${HOME:-} ]] && kj_cache_dir_prepare "$HOME/.kejilion/lib" 700; then
		KJ_CACHE_PATH="$HOME/.kejilion/lib"; return 0
	fi
	KJ_CACHE_PATH=""; return 1
}

kj_locate_mod_candidate() {
	local mod="$1" short="${2:0:12}" candidate
	KJ_CAND_PATH=""
	KJ_CAND_NEEDS_STAGE=0
	for candidate in "${KJ_CACHE_DIR:-}/$mod.$short.sh" "/usr/local/lib/kejilion/$mod.$short.sh" "${HOME:-}/.kejilion/lib/$mod.$short.sh"; do
		[[ $candidate == /* && -f $candidate && ! -L $candidate ]] || continue
		if (( EUID != 0 )) || [[ -O $candidate ]]; then
			KJ_CAND_PATH="$candidate"
			return 0
		fi
	done
	for candidate in "${KJ_SCRIPT_DIR:+$KJ_SCRIPT_DIR/lib/$mod.sh}" "${KJ_SCRIPT_DIR:+$KJ_SCRIPT_DIR/../lib/$mod.sh}" "${KJ_LIB_DIR:+$KJ_LIB_DIR/$mod.sh}"; do
		[[ -n $candidate && -f $candidate && ! -L $candidate ]] || continue
		KJ_CAND_PATH="$candidate"
		if (( EUID == 0 )) && [[ ! -O $candidate ]]; then
			KJ_CAND_NEEDS_STAGE=1
		fi
		return 0
	done
	return 1
}

kj_download_url() {
	local url="$1" dest="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsS --connect-timeout 4 --max-time 60 -o "$dest" "$url" 2>/dev/null
	elif command -v wget >/dev/null 2>&1; then
		wget -q -T 30 -O "$dest" "$url" 2>/dev/null
	else
		return 1
	fi
}

kj_all_modules_cached() {
	local mod expected short cache_dir
	kj_mod_cache_dir 2>/dev/null || return 1
	cache_dir="$KJ_CACHE_PATH"
	while IFS= read -r mod; do
		kj_mod_sha256 "$mod" || return 1
		expected="$KJ_MOD_HASH"
		short="${expected:0:12}"
		[[ -f "$cache_dir/${mod}.${short}.sh" ]] || return 1
	done < <(kj_mod_list)
	return 0
}

kj_fetch_bundle() {
	local cache_dir="" archive="" stage="" primary="${gh_proxy:-https://}" fallback="" prefix ref url mod expected short src_f dest_f all_ok
	[[ -n ${KJ_MOD_BUNDLE_SHA256:-} ]] && command -v tar >/dev/null 2>&1 || return 1
	kj_mod_cache_dir 2>/dev/null || return 1
	cache_dir="$KJ_CACHE_PATH"
	archive=$(umask 077; mktemp "$cache_dir/.bundle.XXXXXX") || return 1
	stage=$(umask 077; mktemp -d "$cache_dir/.stage.XXXXXX") || { rm -f -- "$archive"; return 1; }
	if [[ $primary == "https://" ]]; then
		fallback="https://gh.kejilion.pro/"
	else
		fallback="https://"
	fi
	for prefix in "$primary" "$fallback"; do
		for ref in main "v${sh_v}"; do
			url="${prefix}raw.githubusercontent.com/kejilion/sh/${ref}/lib/modules.tar.gz"
			kj_download_url "$url" "$archive" || continue
			if kj_sha256_file "$archive" && [[ $KJ_SHA256_OUT == "$KJ_MOD_BUNDLE_SHA256" ]]; then
				if tar -xzf "$archive" -C "$stage" 2>/dev/null; then
					all_ok=1
					while IFS= read -r mod; do
						kj_mod_sha256 "$mod" || { all_ok=0; break; }
						expected="$KJ_MOD_HASH"
						short="${expected:0:12}"
						src_f="$stage/${mod}.sh"
						dest_f="$cache_dir/${mod}.${short}.sh"
						if [[ -f $src_f && ! -L $src_f ]] && kj_sha256_file "$src_f" && [[ $KJ_SHA256_OUT == "$expected" ]] && bash -n "$src_f" 2>/dev/null; then
							chmod 644 -- "$src_f" 2>/dev/null || chmod 600 -- "$src_f" 2>/dev/null || true
							mv -f -- "$src_f" "$dest_f" 2>/dev/null || { all_ok=0; break; }
						else
							all_ok=0; break
						fi
					done < <(kj_mod_list)
					if (( all_ok )); then
						rm -rf -- "$archive" "$stage"
						return 0
					fi
				fi
			fi
		done
	done
	rm -rf -- "$archive" "$stage"
	return 1
}

kj_fetch_mod() {
	local mod="$1" expected="$2" short="${2:0:12}" cache_dir="" tmp="" primary="${gh_proxy:-https://}" fallback="" prefix ref url dest
	KJ_FETCHED_PATH=""
	if kj_fetch_bundle && kj_locate_mod_candidate "$mod" "$expected" && (( ! KJ_CAND_NEEDS_STAGE )) && kj_mod_file_trusted "$KJ_CAND_PATH" "$expected"; then
		KJ_FETCHED_PATH="$KJ_CAND_PATH"
		return 0
	fi
	if kj_mod_cache_dir 2>/dev/null; then
		cache_dir="$KJ_CACHE_PATH"
		tmp=$(mktemp "$cache_dir/.${mod}.XXXXXX") || return 1
	else
		tmp=$(mktemp "${TMPDIR:-/tmp}/.kj-${mod}.XXXXXX") || return 1
	fi
	if [[ $primary == "https://" ]]; then
		fallback="https://gh.kejilion.pro/"
	else
		fallback="https://"
	fi
	for prefix in "$primary" "$fallback"; do
		for ref in main "v${sh_v}"; do
			url="${prefix}raw.githubusercontent.com/kejilion/sh/${ref}/lib/${mod}.sh"
			kj_download_url "$url" "$tmp" || continue
			if kj_sha256_file "$tmp" && [[ $KJ_SHA256_OUT == "$expected" ]] && bash -n "$tmp" 2>/dev/null; then
				if [[ -n $cache_dir ]]; then
					dest="$cache_dir/${mod}.${short}.sh"
					chmod 644 -- "$tmp" 2>/dev/null || chmod 600 -- "$tmp" 2>/dev/null || true
					if mv -f -- "$tmp" "$dest" 2>/dev/null; then
						KJ_FETCHED_PATH="$dest"
						return 0
					fi
				fi
				KJ_FETCHED_PATH="$tmp"
				return 0
			fi
		done
	done
	rm -f -- "$tmp"
	echo "错误: 无法加载或校验模块 ${mod} (期望 SHA-256: ${short}...)" >&2
	return 1
}

kj_install_local_modules() {
	local src="$1" src_dir="" lib_src="" cache_dir="" mod expected short tmp
	[[ -n $src && $src != /dev/fd/* ]] || return 0
	case "$src" in
		/*) src_dir="${src%/*}" ;;
		*/*) src_dir="$PWD/${src%/*}" ;;
		*) src_dir="$PWD" ;;
	esac
	if [[ -d $src_dir/lib ]]; then
		lib_src="$src_dir/lib"
	elif [[ -d $src_dir/../lib ]]; then
		lib_src="$src_dir/../lib"
	else
		return 0
	fi
	kj_mod_cache_dir 2>/dev/null || return 0
	cache_dir="$KJ_CACHE_PATH"
	while IFS= read -r mod; do
		kj_mod_sha256 "$mod" || continue
		expected="$KJ_MOD_HASH"
		short="${expected:0:12}"
		[[ -f "$cache_dir/${mod}.${short}.sh" ]] && continue
		if kj_mod_file_trusted "$lib_src/${mod}.sh" "$expected"; then
			tmp=$(mktemp "$cache_dir/.${mod}.XXXXXX") || continue
			if cp -- "$lib_src/${mod}.sh" "$tmp" && chmod 644 -- "$tmp" && mv -f -- "$tmp" "$cache_dir/${mod}.${short}.sh"; then
				:
			else
				rm -f -- "$tmp"
			fi
		elif (( EUID == 0 )) && kj_stage_verified_copy "$lib_src/${mod}.sh" "$expected"; then
			chmod 644 -- "$KJ_STAGED_PATH" 2>/dev/null || true
			mv -f -- "$KJ_STAGED_PATH" "$cache_dir/${mod}.${short}.sh" 2>/dev/null || rm -f -- "$KJ_STAGED_PATH"
		fi
	done < <(kj_mod_list)
}

kj_sync_modules() {
	local mod expected
	while IFS= read -r mod; do
		kj_mod_sha256 "$mod" || return 1
		expected="$KJ_MOD_HASH"
		if kj_locate_mod_candidate "$mod" "$expected" && (( ! KJ_CAND_NEEDS_STAGE )) && kj_mod_file_trusted "$KJ_CAND_PATH" "$expected"; then
			continue
		fi
		kj_fetch_mod "$mod" "$expected" || return 1
		[[ -f $KJ_FETCHED_PATH ]] || return 1
	done < <(kj_mod_list)
}

kj_require() {
	local -a mods=() hashes=() paths=() batch_idx=() batch_paths=()
	local mod idx path mode line hash cleanup_tmp
	for mod in "$@"; do
		[[ $KJ_MOD_LOADED == *":$mod:"* ]] && continue
		kj_mod_sha256 "$mod" || { echo "错误: 未知模块 $mod" >&2; return 1; }
		mods+=("$mod")
		hashes+=("$KJ_MOD_HASH")
		paths+=("")
	done
	(( ${#mods[@]} > 0 )) || return 0

	# Locate fast-path local files with zero forks
	for idx in "${!mods[@]}"; do
		if kj_locate_mod_candidate "${mods[idx]}" "${hashes[idx]}"; then
			if (( ! KJ_CAND_NEEDS_STAGE )); then
				batch_idx+=("$idx")
				batch_paths+=("$KJ_CAND_PATH")
			elif kj_stage_verified_copy "$KJ_CAND_PATH" "${hashes[idx]}"; then
				paths[idx]="$KJ_STAGED_PATH"
			fi
		fi
	done

	# Batch stat + sha256sum across all fast-path modules (at most 2 forks total!)
	if (( ${#batch_paths[@]} > 0 )); then
		local -a ok_idx=() ok_paths=()
		if (( EUID == 0 )); then
			local bi=0
			while IFS= read -r mode; do
				if [[ $mode =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 0022) == 0 )); then
					ok_idx+=("${batch_idx[bi]}")
					ok_paths+=("${batch_paths[bi]}")
				elif kj_stage_verified_copy "${batch_paths[bi]}" "${hashes[batch_idx[bi]]}"; then
					paths[batch_idx[bi]]="$KJ_STAGED_PATH"
				fi
				bi=$((bi + 1))
			done < <(stat -c %a -- "${batch_paths[@]}" 2>/dev/null)
		else
			ok_idx=("${batch_idx[@]}")
			ok_paths=("${batch_paths[@]}")
		fi
		if (( ${#ok_paths[@]} > 0 )); then
			if command -v sha256sum >/dev/null 2>&1; then
				local bi=0
				while IFS= read -r line; do
					hash="${line%% *}"
					if [[ $hash == "${hashes[ok_idx[bi]]}" ]]; then
						paths[ok_idx[bi]]="${ok_paths[bi]}"
					fi
					bi=$((bi + 1))
				done < <(sha256sum -- "${ok_paths[@]}" 2>/dev/null)
			else
				for bi in "${!ok_paths[@]}"; do
					if kj_sha256_file "${ok_paths[bi]}" && [[ $KJ_SHA256_OUT == "${hashes[ok_idx[bi]]}" ]]; then
						paths[ok_idx[bi]]="${ok_paths[bi]}"
					fi
				done
			fi
		fi
	fi

	# Load each verified module (or self-heal fetch online if missing)
	for idx in "${!mods[@]}"; do
		mod="${mods[idx]}"
		[[ $KJ_MOD_LOADED == *":$mod:"* ]] && continue
		path="${paths[idx]}"
		if [[ -z $path ]]; then
			kj_fetch_mod "$mod" "${hashes[idx]}" || return 1
			path="$KJ_FETCHED_PATH"
		fi
		cleanup_tmp=0
		case "$path" in
			"${TMPDIR:-/tmp}/.kj-"*) cleanup_tmp=1 ;;
		esac
		KJ_MOD_LOADED="${KJ_MOD_LOADED}${mod}:"
		# shellcheck disable=SC1090
		if ! source "$path"; then
			KJ_MOD_LOADED="${KJ_MOD_LOADED//:${mod}:/:}"
			(( ! cleanup_tmp )) || rm -f -- "$path"
			return 1
		fi
		(( ! cleanup_tmp )) || rm -f -- "$path"
	done
	return 0
}

kj_builtin_app() {
	local _num="$1"
	kj_require apps_builtin || return 1
	kj_builtin_app_exec "$_num"
}


# 在目标目录内准备两个完整文件，避免并发执行 k 时读到截断的脚本。
kejilion_install_script() (
	local src=$1 home_script="$HOME/kejilion.sh" entry=/usr/local/bin/k tmp="" bin="" backup="" profile
	umask 077
	[[ -f $src && ! -L $src && ! -L $home_script && ! -d $home_script && ! -d $entry ]] || return 1
	tmp=$(mktemp "$HOME/.kejilion.XXXXXX") || return 1
	trap 'rm -f -- "$tmp" "$bin" "$backup"' EXIT
	sed -e "s/^canshu=\"default\"$/canshu=\"$canshu\"/" \
		-e "s/^permission_granted=\"false\"$/permission_granted=\"$permission_granted\"/" \
		-e "s/^ENABLE_STATS=\"true\"$/ENABLE_STATS=\"$ENABLE_STATS\"/" -- "$src" > "$tmp" || return 1
	[[ $(head -n 1 "$tmp") == '#!/bin/bash' ]] && grep -qxF 'kejilion_sh() {' "$tmp" &&
		grep -qxF 'kpanel_protocol_active() {' "$tmp" && grep -Eq '^[[:space:]]+kpanel_backup_center_dispatch "\$@"$' "$tmp" &&
		bash -n "$tmp" || return 1
	chmod 700 "$tmp" || return 1
	if (( EUID == 0 )); then
		bin=$(mktemp /usr/local/bin/.kejilion.XXXXXX) || return 1
		cp -- "$tmp" "$bin" && chmod 755 "$bin" || return 1
		[[ ! -d /usr/bin/k ]] || return 1
		[[ -L /usr/bin/k && $(readlink /usr/bin/k) == "$entry" ]] || ln -sfn "$entry" /usr/bin/k || return 1
	fi
	if [[ ${2:-} == update ]]; then
		[[ -f $home_script && ! -d $home_script.bak ]] || return 1
		backup=$(mktemp "$HOME/.kejilion-backup.XXXXXX") || return 1
		cp -- "$home_script" "$backup" && chmod 700 "$backup" &&
			mv -f -- "$backup" "$home_script.bak" || return 1
	fi
	mv -f -- "$tmp" "$home_script" || return 1
	if [[ -n $bin ]]; then
		if ! mv -f -- "$bin" "$entry"; then
			if [[ ${2:-} == update ]]; then
				mv -f -- "$home_script.bak" "$home_script" || echo "恢复失败，原脚本保存在 $home_script.bak" >&2
			fi
			return 1
		fi
		for profile in ~/.bashrc ~/.profile ~/.bash_profile; do
			if [[ -f $profile && ! -L $profile ]] && grep -q '^alias k=' "$profile"; then
				sed -i '/^alias k=/d' "$profile"
			fi
		done
	fi
	kj_install_local_modules "$src" || true
	if [[ ${2:-} != update ]] && ! kj_all_modules_cached; then
		kj_fetch_bundle >/dev/null 2>&1 || true
	fi
)

kejilion_update_script() (
	local canshu=$1 candidate url
	case "$canshu" in CN|V6|default) ;; *) return 2 ;; esac
	quanju_canshu
	url="${gh_proxy}raw.githubusercontent.com/kejilion/sh/main"
	[[ $canshu != CN ]] || url+="/cn"
	umask 077
	candidate=$(mktemp "$HOME/.kejilion-download.XXXXXX") || return 1
	trap 'rm -f -- "$candidate"' EXIT
	curl -fsS --max-time 60 -o "$candidate" "$url/kejilion.sh" || return 1
	kejilion_install_script "$candidate" update || return 1
	if grep -qxF 'kj_sync_modules() {' "$HOME/kejilion.sh" 2>/dev/null; then
		bash "$HOME/kejilion.sh" --kejilion-sync-modules "$canshu" >/dev/null 2>&1 || true
	fi
)

UserLicenseAgreement() {
	clear
	echo -e "${gl_kjlan}欢迎使用科技lion脚本工具箱${gl_bai}"
	echo "首次使用脚本，请先阅读并同意用户许可协议。"
	echo "用户许可协议: https://blog.kejilion.pro/user-license-agreement/"
	echo -e "----------------------"
	read -e -p "是否同意以上条款？(y/n): " user_input


	if [ "$user_input" = "y" ] || [ "$user_input" = "Y" ]; then
		permission_granted="true"
		send_stats "许可同意"
	else
		send_stats "许可拒绝"
		clear
		exit
	fi
}

kejilion_restore_preferences() {
	if [[ $canshu == default ]]; then
		if kejilion_saved_setting 'canshu="V6"'; then
			canshu="V6"
		elif [[ ${BASH_SOURCE[0]:-} -ef /usr/local/bin/k ]] && kejilion_saved_setting 'canshu="CN"'; then
			canshu="CN"
		fi
		quanju_canshu
	fi
	if kejilion_saved_setting 'ENABLE_STATS="false"'; then ENABLE_STATS="false"; fi
	if [[ $permission_granted == true ]] || kejilion_saved_setting 'permission_granted="true"'; then
		permission_granted="true"
	else
		UserLicenseAgreement
	fi
}

CheckFirstRun_false() {
	if grep -qxF 'permission_granted="false"' /usr/local/bin/k 2>/dev/null; then
		# 旧版定时更新可能只保留了 .bak 中的设置。
		kejilion_restore_preferences
		kejilion_install_script /usr/local/bin/k || echo "无法保存许可设置" >&2
	fi
}

if [ "${1:-}" = "kpanel" ] && [ "${2:-}" = "node" ]; then
	KJ_LIGHT_NODE_PROTOCOL=1
fi

if ! kpanel_protocol_active; then
	if [[ ${1:-} == --kejilion-auto-update && ${BASH_SOURCE[0]:-} -ef /usr/local/bin/k ]]; then
		[[ $permission_granted == true ]] || exit 1
		kejilion_update_script "${2:-}"
		exit $?
	fi
	if [[ ${1:-} == --kejilion-sync-modules ]]; then
		if [[ -n ${2:-} ]]; then
			case "$2" in CN|V6|default) canshu="$2"; quanju_canshu ;; *) exit 2 ;; esac
		fi
		kj_sync_modules
		exit $?
	fi
	# 快捷键和 k 指向同一文件。正常启动只读取脚本自身的设置。
	if [[ ${BASH_SOURCE[0]:-} -ef /usr/local/bin/k ]]; then
		[[ $permission_granted == true ]] || CheckFirstRun_false
	elif [[ ${BASH_SOURCE[0]:-} == "$0" ]]; then
		kejilion_restore_preferences
		# 进程替换或管道没有可复制的源文件，不能从工作目录猜测安装来源。
		if [[ ${0##*/} == kejilion.sh && -f $0 ]]; then
			kejilion_install_script "$0" || echo "无法安装快捷命令，请检查脚本和目录权限" >&2
		fi
	fi
fi

kejilion_main_prompt() {
clear
local kpanel_menu_status="${gl_huang}★ 推荐${gl_bai}"
if [[ -f /home/docker/appno.txt ]] && grep -qxF "kpanel" /home/docker/appno.txt 2>/dev/null; then
	kpanel_menu_status="${gl_lv}[已安装]${gl_bai}"
fi
echo -e "${gl_kjlan}"
echo "╦╔═╔═╗ ╦╦╦  ╦╔═╗╔╗╔ ╔═╗╦ ╦"
echo "╠╩╗║╣  ║║║  ║║ ║║║║ ╚═╗╠═╣"
echo "╩ ╩╚═╝╚╝╩╩═╝╩╚═╝╝╚╝o╚═╝╩ ╩"
echo -e "科技lion脚本工具箱 v$sh_v"
echo -e "命令行输入${gl_huang}k${gl_kjlan}可快速启动脚本${gl_bai}"
echo -e "${gl_kjlan}------------------------${gl_bai}"
echo -e "${gl_kjlan}1.   ${gl_bai}系统信息查询"
echo -e "${gl_kjlan}2.   ${gl_bai}系统更新"
echo -e "${gl_kjlan}3.   ${gl_bai}系统清理"
echo -e "${gl_kjlan}4.   ${gl_bai}基础工具"
echo -e "${gl_kjlan}5.   ${gl_bai}BBR管理"
echo -e "${gl_kjlan}6.   ${gl_bai}Docker管理"
echo -e "${gl_kjlan}7.   ${gl_bai}WARP管理"
echo -e "${gl_kjlan}8.   ${gl_bai}测试脚本合集"
echo -e "${gl_kjlan}9.   ${gl_bai}甲骨文云脚本合集"
echo -e "${gl_huang}10.  ${gl_bai}LDNMP建站"
echo -e "${gl_kjlan}11.  ${gl_bai}应用市场"
echo -e "${gl_kjlan}12.  ${gl_bai}后台工作区"
echo -e "${gl_kjlan}13.  ${gl_bai}系统工具"
echo -e "${gl_kjlan}14.  ${gl_bai}服务器集群控制"
echo -e "${gl_kjlan}15.  ${gl_bai}广告专栏"
echo -e "${gl_kjlan}16.  ${gl_bai}游戏开服脚本合集"
echo -e "${gl_kjlan}------------------------${gl_bai}"
echo -e "${gl_huang}17.  ${gl_bai}KPanel Web管理面板 ${kpanel_menu_status}"
echo -e "${gl_hui}     kejilion.sh 的现代化网页管理界面${gl_bai}"
echo -e "${gl_kjlan}------------------------${gl_bai}"
echo -e "${gl_kjlan}00.  ${gl_bai}脚本更新"
echo -e "${gl_kjlan}------------------------${gl_bai}"
echo -e "${gl_kjlan}0.   ${gl_bai}退出脚本"
echo -e "${gl_kjlan}------------------------${gl_bai}"
read -e -p "请输入你的选择: " choice || return 1
if [[ $choice == 0 ]]; then clear; exit; fi
}

k_info() {
send_stats "k命令参考用例"
echo "-------------------"
echo "视频介绍: https://www.bilibili.com/video/BV1ib421E7it?t=0.1"
echo "以下是k命令参考用例："
echo "启动脚本            k"
echo "安装软件包          k install nano wget | k add nano wget | k 安装 nano wget"
echo "卸载软件包          k remove nano wget | k del nano wget | k uninstall nano wget | k 卸载 nano wget"
echo "更新系统            k update | k 更新"
echo "清理系统垃圾        k clean | k 清理"
echo "重装系统面板        k dd | k 重装"
echo "bbr3控制面板        k bbr3 | k bbrv3"
echo "内核调优面板        k nhyh | k 内核优化"
echo "设置虚拟内存        k swap 2048"
echo "设置虚拟时区        k time Asia/Shanghai | k 时区 Asia/Shanghai"
echo "系统回收站          k trash | k hsz | k 回收站"
echo "系统备份功能        k backup | k bf | k 备份"
echo "ssh远程连接工具     k ssh | k 远程连接"
echo "rsync远程同步工具   k rsync | k 远程同步"
echo "硬盘管理工具        k disk | k 硬盘管理"
echo "内网穿透（服务端）  k frps"
echo "内网穿透（客户端）  k frpc"
echo "软件启动            k start sshd | k 启动 sshd "
echo "软件停止            k stop sshd | k 停止 sshd "
echo "软件重启            k restart sshd | k 重启 sshd "
echo "软件状态查看        k status sshd | k 状态 sshd "
echo "软件开机启动        k enable docker | k autostart docke | k 开机启动 docker "
echo "域名证书申请        k ssl"
echo "域名证书到期查询    k ssl ps"
echo "docker管理平面      k docker"
echo "docker环境安装      k docker install |k docker 安装"
echo "docker容器管理      k docker ps |k docker 容器"
echo "docker镜像管理      k docker img |k docker 镜像"
echo "LDNMP站点管理       k web"
echo "LDNMP缓存清理       k web cache"
echo "安装WordPress       k wp |k wordpress |k wp xxx.com"
echo "安装反向代理        k fd |k rp |k 反代 |k fd xxx.com"
echo "安装负载均衡        k loadbalance |k 负载均衡"
echo "安装L4负载均衡      k stream |k L4负载均衡"
echo "防火墙面板          k fhq |k 防火墙"
echo "开放端口            k dkdk 8080 |k 打开端口 8080"
echo "关闭端口            k gbdk 7800 |k 关闭端口 7800"
echo "放行IP              k fxip 127.0.0.0/8 |k 放行IP 127.0.0.0/8"
echo "阻止IP              k zzip 177.5.25.36 |k 阻止IP 177.5.25.36"
echo "命令收藏夹          k fav | k 命令收藏夹"
echo "应用市场管理        k app"
echo "应用编号快捷管理    k app 26 | k app 1panel | k app npm"
echo "KPanel管理          k app kpanel"
echo "fail2ban管理        k fail2ban | k f2b [status|enable|disable]"
echo "显示系统信息        k info"
echo "ROOT密钥管理        k sshkey"
echo "SSH公钥导入(URL)    k sshkey <url>"
echo "SSH公钥导入(GitHub) k sshkey github <user> "

}

# 先响应首屏和帮助命令。选中业务后继续加载，source 调用仍加载全部函数。
if [[ ${BASH_SOURCE[0]:-} == "$0" ]]; then
	if (( $# == 0 )); then
		kejilion_main_prompt || exit 0
		kejilion_first_choice=$choice
	elif [[ $1 == help || $1 == --help || $1 == -h ]]; then
		k_info
		exit $?
	fi
fi

# KPanel verified modular protocol capabilities (implemented in SHA-256-pinned lib/*.sh):
# - App market: KJ_APP_EXPECTED_CONTAINER_ID KJ_APP_RECONCILE_MARKER KJ_APP_MARKER_RECOVERY
# - Web recipes: KJ_WEB_RECIPE KJ_WEB_DOMAIN KJ_WEB_PROXY_HOST KJ_WEB_PROXY_PORT KPANEL_DELETE_SITE KPANEL_LDNMP_RESULT
#   ldnmp_wp "${KJ_WEB_DOMAIN:-}" ldnmp_Proxy "${KJ_WEB_DOMAIN:-}" "${KJ_WEB_PROXY_HOST:-}" "${KJ_WEB_PROXY_PORT:-}"
#   ldnmp_wp "$@" ldnmp_Proxy "$@"
# - System protocols: KPANEL_SYSTEM_RESOURCE_STATUS KPANEL_SYSTEM_RESOURCE_VERSION
#   KPANEL_NETWORK_OPERATIONS_STATUS KPANEL_NETWORK_OPERATIONS_VERSION
#   KPANEL_ACCOUNT_MANAGEMENT_STATUS --secret-stdin
#   KPANEL_F2B_STATUS KPANEL_F2B_MANAGER_STATUS KPANEL_BBRV3_STATUS (verified)

Kernel_optimize() { kj_require core kernel_bbr && Kernel_optimize "$@"; }
add_sshpasswd() { kj_require core sys_menus && add_sshpasswd "$@"; }
add_ssl() { kj_require core ldnmp && add_ssl "$@"; }
add_swap() { kj_require core && add_swap "$@"; }
add_yuming() { kj_require core ldnmp && add_yuming "$@"; }
allow_ip() { kj_require core net_fw_frp && allow_ip "$@"; }
auto_optimize_dns() { kj_require kpanel_common core kpanel_tuning && auto_optimize_dns "$@"; }
bbr_on() { kj_require core kernel_bbr && bbr_on "$@"; }
bbrv3() { kj_require core kernel_bbr && bbrv3 "$@"; }
block_container_port() { kj_require core docker && block_container_port "$@"; }
block_host_port() { kj_require core docker && block_host_port "$@"; }
block_ip() { kj_require core net_fw_frp && block_ip "$@"; }
break_end() { kj_require core && break_end "$@"; }
builtin_docker_setup() { kj_require core app_market && builtin_docker_setup "$@"; }
check_crontab_installed() { kj_require core && check_crontab_installed "$@"; }
check_docker_app() { kj_require core docker && check_docker_app "$@"; }
check_docker_app_ip() { kj_require core docker && check_docker_app_ip "$@"; }
check_docker_image_update() { kj_require core docker && check_docker_image_update "$@"; }
check_f2b_status() { kj_require kpanel_common core kpanel_f2b && check_f2b_status "$@"; }
check_port() { kj_require core docker && check_port "$@"; }
check_ssh_port_config() { kj_require kpanel_common core kpanel_tuning && check_ssh_port_config "$@"; }
check_waf_status() { kj_require core web_waf && check_waf_status "$@"; }
clamav() { kj_require kpanel_common core kpanel_tuning && clamav "$@"; }
clear_container_rules() { kj_require core docker && clear_container_rules "$@"; }
clear_host_port_rules() { kj_require core docker && clear_host_port_rules "$@"; }
close_port() { kj_require core net_fw_frp && close_port "$@"; }
dd_xitong() { kj_require core kernel_bbr && dd_xitong "$@"; }
delete_backup() { kj_require core sys_menus && delete_backup "$@"; }
disable_ddos_defense() { kj_require core net_fw_frp && disable_ddos_defense "$@"; }
disk_manager() { kj_require core sys_menus && disk_manager "$@"; }
docker_app() { kj_require core app_market && docker_app "$@"; }
docker_app_plus() { kj_require core app_market && docker_app_plus "$@"; }
docker_image() { kj_require core docker && docker_image "$@"; }
docker_ps() { kj_require core docker && docker_ps "$@"; }
elrepo() { kj_require core kernel_bbr && elrepo "$@"; }
enable() { kj_require core && enable "$@"; }
enable_ddos_defense() { kj_require core net_fw_frp && enable_ddos_defense "$@"; }
f2b_install_sshd() { kj_require kpanel_common core kpanel_f2b && f2b_install_sshd "$@"; }
f2b_sshd() { kj_require kpanel_common core kpanel_f2b && f2b_sshd "$@"; }
f2b_status() { kj_require kpanel_common core kpanel_f2b && f2b_status "$@"; }
fail2ban_panel() { kj_require kpanel_common core kpanel_f2b && fail2ban_panel "$@"; }
fetch_github_ssh_keys() { kj_require core sys_menus && fetch_github_ssh_keys "$@"; }
fetch_remote_ssh_keys() { kj_require core sys_menus && fetch_remote_ssh_keys "$@"; }
find_container_by_host_port() { kj_require core docker && find_container_by_host_port "$@"; }
fix_phpfpm_conf() { kj_require core ldnmp && fix_phpfpm_conf "$@"; }
frpc_panel() { kj_require core net_fw_frp && frpc_panel "$@"; }
frps_panel() { kj_require core net_fw_frp && frps_panel "$@"; }
games_server_tools() { kj_require core sys_menus && games_server_tools "$@"; }
generate_access_urls() { kj_require core app_market && generate_access_urls "$@"; }
get_container_ipv4_addresses() { kj_require core docker && get_container_ipv4_addresses "$@"; }
get_frp_ports() { kj_require core net_fw_frp && get_frp_ports "$@"; }
import_sshkey() { kj_require core sys_menus && import_sshkey "$@"; }
install() { kj_require core && install "$@"; }
install_docker() { kj_require core docker && install_docker "$@"; }
install_panel() { kj_require core app_market && install_panel "$@"; }
iptables_open() { kj_require core net_fw_frp && iptables_open "$@"; }
iptables_panel() { kj_require core net_fw_frp && iptables_panel "$@"; }
is_valid_port() { kj_require core net_fw_frp && is_valid_port "$@"; }
kejilion() { kj_require core && kejilion "$@"; }
kejilion_Affiliates() { kj_require core sys_menus && kejilion_Affiliates "$@"; }
kpanel_account_dispatch() { kj_require kpanel_common kpanel_account && kpanel_account_dispatch "$@"; }
kpanel_app_interactive_choice() { kj_require core app_market && kpanel_app_interactive_choice "$@"; }
kpanel_app_interactive_manage_choice() { kj_require core app_market && kpanel_app_interactive_manage_choice "$@"; }
kpanel_app_lock_held() { kj_require core && kpanel_app_lock_held "$@"; }
kpanel_app_source_config() { kj_require core app_market && kpanel_app_source_config "$@"; }
kpanel_app_with_lock() { kj_require core && kpanel_app_with_lock "$@"; }
kpanel_bbrv3_dispatch() { kj_require core kernel_bbr && kpanel_bbrv3_dispatch "$@"; }
kpanel_bbrv3_status() { kj_require core kernel_bbr && kpanel_bbrv3_status "$@"; }
kpanel_disk_management_dispatch() { kj_require kpanel_common kpanel_disk && kpanel_disk_management_dispatch "$@"; }
kpanel_f2b_dispatch() { kj_require kpanel_common core kpanel_f2b && kpanel_f2b_dispatch "$@"; }
kpanel_f2b_enabled() { kj_require kpanel_common core kpanel_f2b && kpanel_f2b_enabled "$@"; }
kpanel_f2b_manager_dispatch() { kj_require kpanel_common core kpanel_f2b && kpanel_f2b_manager_dispatch "$@"; }
kpanel_f2b_manager_service_action() { kj_require kpanel_common core kpanel_f2b && kpanel_f2b_manager_service_action "$@"; }
kpanel_ldnmp_dispatch() { kj_require core ldnmp && kpanel_ldnmp_dispatch "$@"; }
kpanel_ldnmp_event() { kj_require core ldnmp && kpanel_ldnmp_event "$@"; }
kpanel_network_operations_dispatch() { kj_require kpanel_common kpanel_netops && kpanel_network_operations_dispatch "$@"; }
kpanel_network_operations_traffic_run_locked() { kj_require kpanel_common kpanel_netops && kpanel_network_operations_traffic_run_locked "$@"; }
kpanel_network_operations_traffic_version() { kj_require kpanel_common kpanel_netops && kpanel_network_operations_traffic_version "$@"; }
kpanel_node_dispatch() { kj_require kpanel_node && kpanel_node_dispatch "$@"; }
kpanel_proxy_cli() { kj_require core ldnmp && kpanel_proxy_cli "$@"; }
kpanel_run_docker_app_action() { kj_require core app_market && kpanel_run_docker_app_action "$@"; }
kpanel_run_docker_app_install() { kj_require core app_market && kpanel_run_docker_app_install "$@"; }
kpanel_run_http_site() { kj_require core ldnmp && kpanel_run_http_site "$@"; }
kpanel_run_test_noninteractive() { kj_require core tests_oracle && kpanel_run_test_noninteractive "$@"; }
kpanel_run_web_recipe_cli() { kj_require core ldnmp && kpanel_run_web_recipe_cli "$@"; }
kpanel_set_dns_noninteractive() { kj_require kpanel_common core kpanel_tuning && kpanel_set_dns_noninteractive "$@"; }
kpanel_system_resource_cron_capture() { kj_require kpanel_common && kpanel_system_resource_cron_capture "$@"; }
kpanel_system_resource_cron_restore() { kj_require kpanel_common && kpanel_system_resource_cron_restore "$@"; }
kpanel_system_resource_dispatch() { kj_require kpanel_common kpanel_sysres && kpanel_system_resource_dispatch "$@"; }
kpanel_system_resource_firewall_action() { kj_require kpanel_common kpanel_sysres && kpanel_system_resource_firewall_action "$@"; }
kpanel_system_resource_firewall_version() { kj_require kpanel_common kpanel_sysres && kpanel_system_resource_firewall_version "$@"; }
kpanel_system_tuning_dispatch() { kj_require kpanel_common core kpanel_tuning && kpanel_system_tuning_dispatch "$@"; }
kpanel_system_tuning_menu_item() { kj_require kpanel_common core kpanel_tuning && kpanel_system_tuning_menu_item "$@"; }
kpanel_test_catalog() { kj_require core tests_oracle && kpanel_test_catalog "$@"; }
kpanel_virus_scan_dispatch() { kj_require kpanel_common core kpanel_tuning && kpanel_virus_scan_dispatch "$@"; }
kpanel_web_access_password() { kj_require web_site_access && kpanel_web_access_password "$@"; }
kpanel_web_apply_created_access() { kj_require web_site_access && kpanel_web_apply_created_access "$@"; }
kpanel_web_confirm_created_access() { kj_require web_site_access && kpanel_web_confirm_created_access "$@"; }
kpanel_web_force_renew_certificate() { kj_require core ldnmp && kpanel_web_force_renew_certificate "$@"; }
kpanel_web_prepare_config() { kj_require web_site_access && kpanel_web_prepare_config "$@"; }
kpanel_web_prepare_custom_certificate() { kj_require core ldnmp && kpanel_web_prepare_custom_certificate "$@"; }
kpanel_web_reload_site() { kj_require web_site_access && kpanel_web_reload_site "$@"; }
kpanel_web_replace_certificate() { kj_require core ldnmp && kpanel_web_replace_certificate "$@"; }
ldnmp_Proxy() { kj_require core ldnmp && ldnmp_Proxy "$@"; }
ldnmp_Proxy_backend() { kj_require core ldnmp && ldnmp_Proxy_backend "$@"; }
ldnmp_Proxy_backend_stream() { kj_require core ldnmp && ldnmp_Proxy_backend_stream "$@"; }
ldnmp_backup_action() { kj_require core ldnmp && ldnmp_backup_action "$@"; }
ldnmp_web_status() { kj_require core ldnmp && ldnmp_web_status "$@"; }
ldnmp_wp() { kj_require core ldnmp && ldnmp_wp "$@"; }
linux_Oracle() { kj_require core tests_oracle && linux_Oracle "$@"; }
linux_Settings() { kj_require core sys_menus && linux_Settings "$@"; }
linux_backup() { kj_require core sys_menus && linux_backup "$@"; }
linux_bbr() { kj_require core kernel_bbr && linux_bbr "$@"; }
linux_clean() { kj_require core sys_menus && linux_clean "$@"; }
linux_cluster() { kj_require core sys_menus && linux_cluster "$@"; }
linux_docker() { kj_require core docker && linux_docker "$@"; }
linux_fav() { kj_require core sys_menus && linux_fav "$@"; }
linux_info() { kj_require core sys_menus && linux_info "$@"; }
linux_ldnmp() { kj_require core ldnmp && linux_ldnmp "$@"; }
linux_test() { kj_require core tests_oracle && linux_test "$@"; }
linux_tools() { kj_require core sys_menus && linux_tools "$@"; }
linux_trash() { kj_require core sys_menus && linux_trash "$@"; }
linux_update() { kj_require core sys_menus && linux_update "$@"; }
list_backups() { kj_require core sys_menus && list_backups "$@"; }
moltbot_menu() { kj_require core openclaw && moltbot_menu "$@"; }
net_menu() { kj_require core net_fw_frp && net_menu "$@"; }
new_ssh_port() { kj_require kpanel_common core kpanel_tuning && new_ssh_port "$@"; }
nginx_config_update() { kj_require core nginx_update && nginx_config_update "$@"; }
nginx_update_transaction() { kj_require core nginx_update && nginx_update_transaction "$@"; }
nginx_waf() { kj_require core web_waf && nginx_waf "$@"; }
nginx_waf_configure() { kj_require core web_waf && nginx_waf_configure "$@"; }
open_port() { kj_require core net_fw_frp && open_port "$@"; }
optimize_balanced() { kj_require core kernel_bbr && optimize_balanced "$@"; }
optimize_web_server() { kj_require core kernel_bbr && optimize_web_server "$@"; }
prefer_ipv4() { kj_require kpanel_common core kpanel_tuning && prefer_ipv4 "$@"; }
refresh_apps_catalog() { kj_require core app_market && refresh_apps_catalog "$@"; }
remove() { kj_require core && remove "$@"; }
restart() { kj_require core && restart "$@"; }
restart_ssh() { kj_require kpanel_common core kpanel_tuning && restart_ssh "$@"; }
rsync_manager() { kj_require core sys_menus && rsync_manager "$@"; }
run_ai_cli_manager() { kj_require core app_market && run_ai_cli_manager "$@"; }
run_task() { kj_require core sys_menus && run_task "$@"; }
save_iptables_rules() { kj_require core net_fw_frp && save_iptables_rules "$@"; }
set_dns_ui() { kj_require kpanel_common core kpanel_tuning && set_dns_ui "$@"; }
set_timedate() { kj_require core && set_timedate "$@"; }
setup_docker_dir() { kj_require core docker && setup_docker_dir "$@"; }
shared_waf() { kj_require core web_waf && shared_waf "$@"; }
shared_waf_cached() { kj_require core web_waf && shared_waf_cached "$@"; }
shared_waf_mode() { kj_require core web_waf && shared_waf_mode "$@"; }
shared_waf_refresh() { kj_require core web_waf && shared_waf_refresh "$@"; }
shared_waf_remove_rotation() { kj_require core web_waf && shared_waf_remove_rotation "$@"; }
ssh_manager() { kj_require core sys_menus && ssh_manager "$@"; }
sshkey_panel() { kj_require core sys_menus && sshkey_panel "$@"; }
ssl_ps() { kj_require core ldnmp && ssl_ps "$@"; }
start() { kj_require core && start "$@"; }
status() { kj_require core && status "$@"; }
stop() { kj_require core && stop "$@"; }
stream_panel() { kj_require core ldnmp && stream_panel "$@"; }
switch_mirror() { kj_require core sys_menus && switch_mirror "$@"; }
systemctl() { kj_require core && systemctl "$@"; }
web_ban_clear() { kj_require core web_waf && web_ban_clear "$@"; }
web_ban_install() { kj_require core web_waf && web_ban_install "$@"; }
web_ban_remove() { kj_require core web_waf && web_ban_remove "$@"; }
web_cache() { kj_require core ldnmp && web_cache "$@"; }
web_del() { kj_require core ldnmp && web_del "$@"; }
web_optimization() { kj_require core ldnmp && web_optimization "$@"; }
web_security() { kj_require core ldnmp && web_security "$@"; }
yt_menu_pro() { kj_require core tests_oracle && yt_menu_pro "$@"; }

get_public_ip() {
	curl -fs --max-time 3 --max-filesize 64 https://ipinfo.io/ip && echo
}

get_local_ip() {
	ip route get 8.8.8.8 2>/dev/null | grep -oP 'src \K[^ ]+' ||
		hostname -I 2>/dev/null | awk '{print $1}' ||
		ifconfig 2>/dev/null | grep -E 'inet [0-9]' | grep -v '127.0.0.1' | awk '{print $2}' | head -n1
}

ip_address() {
	# 三个查询并行，失败时清空结果，不沿用上次查询的地址。
	{
		IFS= read -r public_ip <&3 || :
		IFS= read -r isp_info <&4 || :
		IFS= read -r ipv6_address <&5 || :
	} 3< <(get_public_ip) \
	  4< <(curl -fs --max-time 3 --max-filesize 1024 https://ipinfo.io/org) \
	  5< <(curl -fs --max-time 1 --max-filesize 64 https://v6.ipinfo.io/ip)
	[[ $public_ip =~ ^[0-9a-fA-F:.]+$ ]] || public_ip=""
	[[ $ipv6_address =~ ^[0-9a-fA-F:]+$ ]] || ipv6_address=""
	ipv4_address="$public_ip"
	if [[ ${isp_info,,} =~ chinanet|mobile|unicom|telecom ]]; then
		ipv4_address=$(get_local_ip)
	fi
}

ssh_port_listening() {
	ss -H -ltnp "sport = :$1" 2>/dev/null | grep -F '"sshd"' >/dev/null
}

kpanel_ssh_port_noninteractive() {
	declare -F new_ssh_port >/dev/null 2>&1 || kj_require kpanel_tuning || return 1
	[ "${KJ_SSH_PORT_NONINTERACTIVE:-}" = "1" ] || return 2
	[ "$EUID" -eq 0 ] || {
		echo "错误: KPanel SSH 端口协议必须以 root 运行"
		return 1
	}
	[ "$#" -eq 1 ] || {
		echo "错误: SSH 端口协议需要一个端口号"
		return 1
	}

	local new_port="$1"
	[[ "$new_port" =~ ^[0-9]{1,5}$ ]] && [ "$new_port" -ge 1 ] && [ "$new_port" -le 65535 ] || {
		echo "错误: SSH 端口必须为 1-65535"
		return 1
	}
	[ -f /etc/ssh/sshd_config ] && [ ! -L /etc/ssh/sshd_config ] || {
		echo "错误: 未找到可管理的 OpenSSH 配置"
		return 1
	}
	command -v sshd >/dev/null 2>&1 && command -v ss >/dev/null 2>&1 || {
		echo "错误: SSH 配置校验或监听检查工具不可用"
		return 1
	}
	check_ssh_port_config || {
		echo "错误: 当前 SSH 配置语法验证失败"
		return 1
	}

	new_port=$((10#$new_port))
	local configured_ports
	configured_ports="$(sshd -T | awk '$1 == "port" {print $2}' | sort -nu)" || return 1
	if [ "$configured_ports" = "$new_port" ] && ssh_port_listening "$new_port"; then
		echo "KPANEL_SSH_PORT $new_port"
		echo "KPANEL_SSH_RESULT unchanged"
		return 0
	fi

	# 复用现有 SSH 修改主业务；适配层只负责非交互校验和机器可读结果。
	new_ssh_port "$new_port" || return 1
	if ! grep -Eq "^[[:space:]]*Port[[:space:]]+${new_port}([[:space:]]|$)" /etc/ssh/sshd_config; then
		echo "错误: SSH 端口修改后回读验证失败"
		return 1
	fi
	if ! sshd -t; then
		echo "错误: SSH 配置语法验证失败"
		return 1
	fi
	echo "KPANEL_SSH_PORT $new_port"
	echo "KPANEL_SSH_RESULT applied"
}

kpanel_node_procd_helpers_template() {
	cat <<'KPANEL_NODE_PROCD_HELPERS'
# Shared installer/updater checks. No distribution names or writable config
# select the privileged service backend.
kpanel_node_procd_trusted_path() {
	local path="$1" mode
	[ ! -L "$path" ] && { [ -f "$path" ] || [ -d "$path" ]; } || return 1
	[ "$(stat -c '%u' "$path")" = 0 ] || return 1
	mode="$(stat -c '%a' "$path")" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [ $((8#$mode & 8#022)) -eq 0 ]
}
kpanel_node_procd_capable() {
	local path command_path
	[ "$(cat /proc/1/comm 2>/dev/null)" = procd ] || return 1
	for path in /etc /etc/init.d /etc/rc.common /lib /lib/functions /lib/functions/procd.sh; do
		kpanel_node_procd_trusted_path "$path" || return 1
	done
	[ -f /etc/rc.common ] && [ -f /lib/functions/procd.sh ] || return 1
	for path in ubus jsonfilter; do
		command_path="$(type -P "$path")" || return 1
		command_path="$(readlink -f "$command_path")" || return 1
		[ -x "$command_path" ] && kpanel_node_procd_trusted_path "$command_path" || return 1
	done
	ubus -t 5 call service list '{"name":"kejilion-node"}' >/dev/null 2>&1
}
kpanel_node_procd_pid() {
	local service="${1%.service}" data running pid
	case "$service" in kejilion-node|kejilion-node-terminal|kejilion-node-ssh-login|kejilion-node-file) ;; *) return 1 ;; esac
	data="$(ubus -t 5 call service list "{\"name\":\"${service}\"}" 2>/dev/null)" || return 1
	running="$(printf '%s' "$data" | jsonfilter -e "@['${service}'].instances.main.running")" || return 1
	[ "$running" = true ] || return 1
	pid="$(printf '%s' "$data" | jsonfilter -e "@['${service}'].instances.main.pid")" || return 1
	[[ "$pid" =~ ^[1-9][0-9]*$ ]] && [ -e "/proc/${pid}/exe" ] || return 1
	printf '%s\n' "$pid"
}
KPANEL_NODE_PROCD_HELPERS
}

kpanel_node_lock_template() {
	cat <<'KPANEL_NODE_LIFECYCLE'
# Shared by the installer and its generated updater. Keep the inode outside
# the removable installation; unlinking a held flock creates two lock owners.
kpanel_node_release_lock() {
	[ "${kpanel_legacy_lock_owned:-false}" != true ] || rmdir -- /run/lock/kejilion-node-update.lock 2>/dev/null || true
}
kpanel_node_acquire_lock() {
	local lifecycle_lock=/run/kejilion-node-lifecycle.lock
	local home=/usr/local/lib/kejilion-node legacy_lock=/run/lock/kejilion-node-update.lock
	local legacy_marker="${home}/legacy-update.pid" legacy_pid legacy_start process argument script_file
	kpanel_legacy_lock_owned=false
	[ ! -L "$lifecycle_lock" ] && { [ ! -e "$lifecycle_lock" ] || [ -f "$lifecycle_lock" ]; } || return 1
	[ ! -e "$lifecycle_lock" ] || [ "$(stat -c '%u' "$lifecycle_lock")" = 0 ] || return 1
	# The installer passes the same open-file description to its child updater.
	# Do not trust an environment flag as proof of lock ownership.
	if [ /proc/self/fd/8 -ef "$lifecycle_lock" ] && flock -n 8; then
		return 0
	fi
	local previous_umask="$(umask)"
	umask 077
	exec 8>>"$lifecycle_lock" || { umask "$previous_umask"; return 1; }
	umask "$previous_umask"
	if ! flock -n 8; then
		echo "another KPanel lightweight node lifecycle operation is running; retry when it finishes" >&2
		return 1
	fi
	chmod 0600 "$lifecycle_lock" || return 1
	# Bridge the previous flock updater before inspecting its PID marker. Keep
	# this descriptor open through enrollment, activation and uninstall as well.
	if [ -d "$home" ]; then
		[ ! -L "$home" ] && [ ! -L "${home}/update.lock" ] || return 1
		exec 9>>"${home}/update.lock" || return 1
		if ! flock -n 9; then
			echo "another KPanel lightweight node update is running" >&2
			return 1
		fi
	fi
	if [ -e "$legacy_marker" ] || [ -L "$legacy_marker" ]; then
		if [ -L "$legacy_marker" ] || [ ! -f "$legacy_marker" ] ||
			! read -r legacy_pid legacy_start <"$legacy_marker" ||
			! [[ "$legacy_pid" =~ ^[1-9][0-9]*$ && "$legacy_start" =~ ^[0-9]+$ ]]; then
			echo "KPanel legacy updater identity is invalid; inspect ${legacy_marker} first" >&2
			return 1
		fi
		if [ "$(awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/${legacy_pid}/stat" 2>/dev/null || true)" = "$legacy_start" ]; then
			echo "previous KPanel lightweight node updater is still finishing" >&2
			return 1
		fi
	fi
	if ! mkdir -- "$legacy_lock" 2>/dev/null; then
		[ ! -L "$legacy_lock" ] && [ -d "$legacy_lock" ] && [ -r /proc/self/stat ] || return 1
		[ "$(stat -c '%u' "$legacy_lock")" = 0 ] || return 1
		for process in /proc/[0-9]*; do
			[ "${process##*/}" != "$BASHPID" ] || continue
			script_file="$(readlink "${process}/fd/255" 2>/dev/null || true)"
			if [ "${script_file% (deleted)}" = "${home}/update.sh" ]; then
				echo "legacy KPanel update lock is still in use" >&2; return 1
			fi
			if [ ! -r "${process}/cmdline" ]; then
				[ ! -d "$process" ] && continue
				return 1
			fi
			while IFS= read -r -d '' argument; do
				if [ "$argument" = "${home}/update.sh" ]; then
					echo "legacy KPanel update lock is still in use" >&2; return 1
				fi
			done <"${process}/cmdline" || return 1
		done
		# Never recursively remove unknown contents or a competing old owner.
		rmdir -- "$legacy_lock" && mkdir -- "$legacy_lock" || return 1
		echo "Recovered an inactive KPanel lightweight node update lock."
	fi
	kpanel_legacy_lock_owned=true
	trap kpanel_node_release_lock EXIT
	trap 'echo "KPanel lightweight node update interrupted; run the command again to retry." >&2; exit 130' INT
	trap 'exit 143' HUP TERM
	rm -f -- "$legacy_marker"
}
KPANEL_NODE_LIFECYCLE
}

kpanel_node_write_updater() {
	"$KPANEL_NODE_INSTALL_BIN" -d -o root -g root -m 0755 "$KPANEL_NODE_HOME" || return 1
	local updater_temporary
	updater_temporary="$(mktemp "${KPANEL_NODE_HOME}/.update.sh.XXXXXX")" || return 1
	printf '#!/bin/bash\n' >"$updater_temporary" || return 1
	kpanel_node_lock_template >>"$updater_temporary" || return 1
	kpanel_node_procd_helpers_template >>"$updater_temporary" || return 1
	cat >>"$updater_temporary" <<'KPANEL_NODE_UPDATE'
# KPANEL_NODE_RUNTIME_GENERATION=7
set -euo pipefail

# Compare release identities without trusting the mirror's latest selection.
# Return 0 for a downgrade, 1 for equal/newer, 2 for an invalid identity.
kpanel_node_version_is_older() {
	local expression='^v?(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})(-rc\.([1-9][0-9]{0,8}))?$'
	[[ "$1" =~ $expression ]] || return 2
	local candidate=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[5]:-}")
	[[ "$2" =~ $expression ]] || return 2
	local installed=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[5]:-}")
	local index
	for index in 0 1 2; do
		(( 10#${candidate[$index]} < 10#${installed[$index]} )) && return 0
		(( 10#${candidate[$index]} > 10#${installed[$index]} )) && return 1
	done
	[ -n "${candidate[3]}" ] || return 1
	[ -n "${installed[3]}" ] || return 0
	(( 10#${candidate[3]} < 10#${installed[3]} )) && return 0
	return 1
}

mode="${1:-update}"
case "$mode" in
	install|update) ;;
	*) echo "unsupported update mode" >&2; exit 2 ;;
esac
case "$(uname -m)" in
	x86_64|amd64) arch="amd64" ;;
	aarch64|arm64) arch="arm64" ;;
	*) echo "unsupported CPU architecture" >&2; exit 1 ;;
esac

home_dir="/usr/local/lib/kejilion-node"
binary_name="kejilion-node-linux-${arch}"
binary_path="${home_dir}/kejilion-node"
# Resolve releases at the origin: script-delivery proxies can rewrite literal
# GitHub URLs and hide the redirects that bind the checksum to one release.
github_host="github.com"
base_url="https://${github_host}/kejilion/KPanel/releases/latest/download"
# Fallback when github.com or its release CDN is unreachable (mainland China,
# IPv6-only hosts). The mirror belongs to the kejilion.sh author, who already
# serves this script, and follows GitHub's release redirect itself.
mirror_prefix="https://gh.kejilion.pro/"
temporary_dir=""

kpanel_node_acquire_lock || exit 1
# A single credential-free observation; lifecycle lock serializes every writer.
update_checked_at="$(date +%s)"
update_result=running
update_error=""
optional_degraded=false
write_update_status() {
	local result="$1" error="$2" finished="$3" directory=/etc/kejilion-node
	local status_file="$directory/update-status.json" gid status_temporary
	gid="$(id -g kejilion-node)" || return 1
	[ -d "$directory" ] && [ ! -L "$directory" ] && [ "$(stat -c '%u:%g:%a' "$directory")" = "0:$gid:750" ] || return 1
	if [ -e "$status_file" ] || [ -L "$status_file" ]; then
		[ -f "$status_file" ] && [ ! -L "$status_file" ] && [ "$(stat -c '%u:%g:%a:%h' "$status_file")" = "0:$gid:640:1" ] || return 1
	fi
	status_temporary="$directory/.update-status.pending"
	# One fixed staging file also bounds residue after SIGKILL. Never follow it.
	if [ -e "$status_temporary" ] || [ -L "$status_temporary" ]; then
		[ -f "$status_temporary" ] && [ ! -L "$status_temporary" ] && [ "$(stat -c '%u:%h' "$status_temporary")" = "0:1" ] || return 1
		rm -f -- "$status_temporary" || return 1
	fi
	(umask 077; set -C; : >"$status_temporary") || return 1
	if ! printf '{"state":"%s","checkedAt":%s,"finishedAt":%s,"errorCode":"%s"}\n' "$result" "$update_checked_at" "$finished" "$error" >"$status_temporary" ||
		! chown "0:$gid" "$status_temporary" || ! chmod 0640 "$status_temporary" || ! mv -f -- "$status_temporary" "$status_file"; then
		rm -f -- "$status_temporary"
		return 1
	fi
}
cleanup() {
	local exit_code=$? finished
	trap - EXIT
	if [ "$update_result" = running ]; then
		update_result=failed
		[ -n "$update_error" ] || update_error=internal
	fi
	if [ "$exit_code" = 130 ] || [ "$exit_code" = 143 ]; then update_result=interrupted; update_error=interrupted; fi
	if [ "$exit_code" = 0 ] && [ "$optional_degraded" = true ]; then update_result=degraded; update_error=optional_service; fi
	finished="$(date +%s)"
	write_update_status "$update_result" "$update_error" "$finished" || echo "KPanel update status could not be recorded." >&2
	[ -z "$temporary_dir" ] || rm -rf -- "$temporary_dir"
	kpanel_node_release_lock
	exit "$exit_code"
}
trap cleanup EXIT
trap 'echo "KPanel lightweight node update interrupted; run the command again to retry." >&2; exit 130' INT
trap 'exit 143' HUP TERM
write_update_status running '' 0 || echo "KPanel update status could not be recorded." >&2

# Old release assets only migrate in kejilion-node-update.*. The new staging
# namespace prevents their `version` probe from restoring an obsolete updater.
temporary_dir="$(mktemp -d /tmp/kejilion-node-release.XXXXXX)"

quiet=false
[ "${KPANEL_NODE_QUIET:-0}" != "1" ] || quiet=true
curl_progress=(--silent --show-error)
if [ "$quiet" != true ] && [ -t 2 ]; then
	curl_progress=(--progress-bar --show-error)
fi
update_error=release_check
[ "$quiet" = true ] || echo "Checking KPanel lightweight node release..."
# GitHub is tried first with a short budget so an unreachable host falls back
# to the mirror within about a minute instead of after every retry.
manifest_source=github
if ! curl --proto '=https' --proto-redir '=https' --tlsv1.2 --fail --location "${curl_progress[@]}" \
	--connect-timeout 10 --max-time 30 --retry 1 --retry-delay 2 --retry-max-time 45 \
	--max-filesize 65536 --dump-header "${temporary_dir}/headers" \
	-o "${temporary_dir}/SHA256SUMS" "${base_url}/SHA256SUMS"; then
	manifest_source=mirror
	[ "$quiet" = true ] || echo "github.com is unreachable; using the gh.kejilion.pro mirror..."
	if ! curl --proto '=https' --proto-redir '=https' --tlsv1.2 --fail --location "${curl_progress[@]}" \
		--connect-timeout 15 --max-time 60 --retry 3 --retry-delay 5 --retry-max-time 240 \
		--max-filesize 65536 \
		-o "${temporary_dir}/SHA256SUMS" "${mirror_prefix}${base_url}/SHA256SUMS"; then
		echo "KPanel release check failed; check access to github.com or gh.kejilion.pro and retry." >&2
		exit 1
	fi
fi
update_error=manifest
expected="$(awk -v name="$binary_name" '$2 == name { print $1 }' "${temporary_dir}/SHA256SUMS")"
printf '%s' "$expected" | grep -Eq '^[0-9a-f]{64}$' || {
	echo "release checksum is unavailable" >&2
	exit 1
}
if [ "$manifest_source" = github ]; then
	# The first redirect binds the manifest to a release; the following CDN redirect
	# must never be used as a base URL or mixed with a later value of latest.
	release_url="$(awk 'tolower($1) == "location:" { sub(/\r$/, "", $2); print $2 }' "${temporary_dir}/headers" |
		grep -E '^https://github[.]com/kejilion/KPanel/releases/download/v[0-9]+\.[0-9]+\.[0-9]+/SHA256SUMS$' | tail -n 1 || true)"
	[ -n "$release_url" ] || { echo "release manifest redirect is invalid" >&2; exit 1; }
	release_base="${release_url%/SHA256SUMS}"
else
	# The mirror resolves latest itself, so no tag is visible. The binary comes
	# from the same latest; a release published in between fails the checksum
	# below and the next run retries.
	release_base="${mirror_prefix}${base_url}"
fi

file_service="kejilion-node-file.service"
update_init_system=""
if [ "$(cat /proc/1/comm 2>/dev/null)" = procd ]; then
	kpanel_node_procd_capable || { echo "KPanel lightweight node requires a running, trusted procd service manager with ubus/jsonfilter" >&2; exit 1; }
	update_init_system=procd
elif [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
	update_init_system=systemd
elif [ -d /run/openrc ] && command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1 &&
	command -v supervise-daemon >/dev/null 2>&1 && command -v logger >/dev/null 2>&1; then
	update_init_system=openrc
else
	echo "KPanel lightweight node requires a running systemd, OpenRC or native procd service manager" >&2
	exit 1
fi
if [ "$update_init_system" = systemd ]; then
	file_service_path="/etc/systemd/system/${file_service}"
else
	file_service_path="/etc/init.d/${file_service%.service}"
fi
file_service_definition_changed=false

updater_service_name() {
	case "$update_init_system" in
		openrc|procd) printf '%s\n' "${1%.service}" ;;
		*) printf '%s\n' "$1" ;;
	esac
}

updater_service_exists() {
	local service
	service="$(updater_service_name "$1")" || return 1
	case "$update_init_system" in
		systemd) systemctl cat "$service" >/dev/null 2>&1 ;;
		openrc) [ -f "/etc/init.d/${service}" ] && [ ! -L "/etc/init.d/${service}" ] && [ -x "/etc/init.d/${service}" ] ;;
		procd) [ -x "/etc/init.d/${service}" ] && kpanel_node_procd_trusted_path "/etc/init.d/${service}" ;;
	esac
}

updater_service_action() {
	local action="$1" service
	service="$(updater_service_name "$2")" || return 1
	case "$update_init_system" in
		systemd) systemctl "$action" "$service" ;;
		openrc)
			case "$action" in
				enable) rc-update add "$service" default ;;
				is-active) rc-service "$service" status >/dev/null 2>&1 ;;
				restart) rc-service "$service" restart ;;
				*) return 2 ;;
			esac
			;;
		procd)
			updater_service_exists "$service" || return 1
			case "$action" in
				is-active) kpanel_node_procd_pid "$service" >/dev/null ;;
				enable|restart) "/etc/init.d/${service}" "$action" ;;
				*) return 2 ;;
			esac
			;;
	esac
}

ensure_file_service_unit() {
	if [ -e "$file_service_path" ] || [ -L "$file_service_path" ]; then
		[ -f "$file_service_path" ] && [ ! -L "$file_service_path" ] || return 1
		[ "$(stat -c '%u' "$file_service_path")" = "0" ] || return 1
		[ $(( 8#$(stat -c '%a' "$file_service_path") & 8#022 )) -eq 0 ] || return 1
	fi
	local template legacy_template="" unit_temporary
	if [ "$update_init_system" = procd ]; then
		template="${temporary_dir}/file.procd"
		cat >"$template" <<'KPANEL_NODE_FILE_PROCD'
#!/bin/sh /etc/rc.common
# KPanel managed procd service
USE_PROCD=1
START=95
STOP=10

start_service() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	procd_open_instance main
	procd_set_param command /bin/sh -c 'umask 077; exec /usr/local/lib/kejilion-node/kejilion-node file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json'
	procd_set_param user root
	procd_set_param group root
	procd_set_param respawn 3600 15 0
	procd_set_param term_timeout 30
	procd_set_param stdout 1
	procd_set_param stderr 1
	grep -q no_new_privs /lib/functions/procd.sh && procd_set_param no_new_privs 1
	procd_close_instance
}
KPANEL_NODE_FILE_PROCD
		if [ -f "$file_service_path" ]; then
			cmp -s "$file_service_path" "$template" && return 0
			echo "KPanel file service has custom settings; retaining the existing procd service" >&2
			return 0
		fi
		unit_temporary="$(mktemp "${file_service_path}.XXXXXX")" || return 1
		if ! install -o root -g root -m 0755 "$template" "$unit_temporary" || ! mv -f -- "$unit_temporary" "$file_service_path"; then
			rm -f -- "$unit_temporary"
			return 1
		fi
		file_service_definition_changed=true
		return 0
	fi
	if [ "$update_init_system" = openrc ]; then
		template="${temporary_dir}/file.openrc"
		cat >"$template" <<'KPANEL_NODE_FILE_OPENRC'
#!/sbin/openrc-run

name="KPanel Lightweight Node File Manager"
description="Privileged file broker for KPanel lightweight node"
command="/usr/local/lib/kejilion-node/kejilion-node"
command_args="file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json"
command_user="root:root"
directory="/"
pidfile="/run/kejilion-node/kejilion-node-file.pid"
supervisor="supervise-daemon"
respawn_delay=15
respawn_max=0
retry="TERM/30/KILL/5"
stopgroup=true
umask=0077
output_logger="logger -t kejilion-node-file"
error_logger="logger -t kejilion-node-file"
no_new_privs=true

depend() {
	need localmount
	use net logger
}

start_pre() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	checkpath --directory --mode 0750 --owner root:root /run/kejilion-node
}
KPANEL_NODE_FILE_OPENRC
		if [ -f "$file_service_path" ]; then
			cmp -s "$file_service_path" "$template" && return 0
			echo "KPanel file service has custom settings; retaining the existing OpenRC service" >&2
			return 0
		fi
		unit_temporary="$(mktemp "${file_service_path}.XXXXXX")" || return 1
		if ! install -o root -g root -m 0755 "$template" "$unit_temporary" || ! mv -f -- "$unit_temporary" "$file_service_path"; then
			rm -f -- "$unit_temporary"
			return 1
		fi
		file_service_definition_changed=true
		return 0
	fi
	template="${temporary_dir}/file.service"
	legacy_template="${temporary_dir}/file.legacy.service"
	cat >"$template" <<'KPANEL_NODE_FILE_SERVICE'
[Unit]
Description=KPanel Lightweight Node File Manager
After=network-online.target
Wants=network-online.target
ConditionPathExists=/etc/kejilion-node/node.json

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=/
ExecStart=/usr/local/lib/kejilion-node/kejilion-node file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json
Restart=on-failure
RestartSec=15s
NoNewPrivileges=true
PrivateTmp=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictRealtime=true
RestrictNamespaces=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
SystemCallArchitectures=native
UMask=0077

[Install]
WantedBy=multi-user.target
KPANEL_NODE_FILE_SERVICE
	if [ -f "$file_service_path" ]; then
		cmp -s "$file_service_path" "$template" && return 0
		# Repair only the exact installer-owned legacy template. Preserve custom
		# units and drop-ins; never erase an administrator's service policy.
		# The original managed unit also required terminal.json before file-broker
		# could start. Compare that complete historical variant, not arbitrary edits.
		sed -e '/^ConditionPathExists=/aConditionPathExists=/etc/kejilion-node/terminal.json' \
			-e 's/^RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6$/RestrictAddressFamilies=AF_UNIX/' "$template" >"$legacy_template"
		if ! cmp -s "$file_service_path" "$legacy_template" && ! sed 's/^RestrictAddressFamilies=AF_UNIX$/RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6/' "$file_service_path" | cmp -s - "$template"; then
			echo "KPanel file service has custom settings; retaining the existing unit" >&2
			return 0
		fi
	fi
	unit_temporary="$(mktemp "${file_service_path}.XXXXXX")" || return 1
	if ! install -o root -g root -m 0644 "$template" "$unit_temporary" || ! mv -f -- "$unit_temporary" "$file_service_path"; then
		rm -f -- "$unit_temporary"
		return 1
	fi
	file_service_definition_changed=true
	systemctl daemon-reload
}

service_running_current() {
	local service="$1" pid
	updater_service_action is-active "$service" || return 1
	case "$update_init_system" in
		systemd) pid="$(systemctl show "$service" --property=MainPID --value)" || return 1 ;;
		openrc) pid="$(cat "/run/kejilion-node/$(updater_service_name "$service").pid" 2>/dev/null)" || return 1 ;;
		procd) pid="$(kpanel_node_procd_pid "$service")" || return 1 ;;
	esac
	[[ "$pid" =~ ^[1-9][0-9]*$ ]] && [ "/proc/${pid}/exe" -ef "$binary_path" ]
}
wait_for_service() {
	local service="$1" attempt
	for attempt in {1..20}; do
		if service_running_current "$service"; then
			sleep 0.25
			service_running_current "$service" && return 0
		fi
		sleep 0.25
	done
	return 1
}

repair_config_access() {
	local directory="/etc/kejilion-node" config="/etc/kejilion-node/node.json" gid owner group mode
	[ -e "$config" ] || return 0
	[ -d "$directory" ] && [ ! -L "$directory" ] && [ -f "$config" ] && [ ! -L "$config" ] || return 1
	gid="$(id -g kejilion-node)" || return 1
	[ "$(id -gn kejilion-node)" = "kejilion-node" ] || return 1
	[ "$(stat -c '%u:%g:%a' "$directory")" = "0:${gid}:750" ] || return 1
	read -r owner group mode < <(stat -c '%u %g %a' "$config")
	[ "$owner" = "0" ] && { [ "$group" = "0" ] || [ "$group" = "$gid" ]; } || return 1
	case "$mode" in 600|640) ;; *) return 1 ;; esac
	# Restore only the installer-owned telemetry credential, never terminal keys
	# or a caller-supplied path. Older file brokers accidentally made it 0600.
	chown "root:${gid}" "$config" && chmod 0640 "$config"
}
restart_required=false
if [ "$mode" = "update" ] && updater_service_exists kejilion-node.service; then
	restart_required=true
fi

restart_optional_services() {
	if ! ensure_file_service_unit; then
		optional_degraded=true
		echo "KPanel lightweight node updated; file service unit is unavailable" >&2
	fi
	updater_service_action enable "$file_service" >/dev/null 2>&1 || optional_degraded=true
	# Telemetry is the core update contract. Optional brokers can be unavailable
	# on older centers; their failure must not roll back a healthy reporting node.
	local service
	for service in kejilion-node-terminal.service kejilion-node-ssh-login.service kejilion-node-file.service; do
		if updater_service_exists "$service"; then
			if service_running_current "$service" && { [ "$service" != "$file_service" ] || [ "$file_service_definition_changed" != true ]; }; then continue; fi
			if ! updater_service_action restart "$service" || ! wait_for_service "$service"; then
				optional_degraded=true
				echo "KPanel lightweight node updated; optional service unavailable: ${service}" >&2
			fi
		fi
	done
}
restart_services() {
	update_error=config
	repair_config_access || return 1
	update_error=restart
	updater_service_action restart kejilion-node.service || return 1
	wait_for_service kejilion-node.service || return 1
	restart_optional_services
}

if [ -f "$binary_path" ] && [ "$(sha256sum "$binary_path" | awk '{print $1}')" = "$expected" ]; then
	if [ "$restart_required" = "true" ] && ! service_running_current kejilion-node.service; then
		restart_services || { echo "installed node is current but restart failed" >&2; exit 1; }
	elif [ "$restart_required" = "true" ]; then
		update_error=config
		repair_config_access || { echo "node configuration access is invalid" >&2; exit 1; }
		restart_optional_services
	fi
	update_result=current; update_error=""
	[ "$quiet" = true ] || echo "KPanel lightweight node is already up to date."
	exit 0
fi

update_error=download
[ "$quiet" = true ] || echo "Downloading KPanel lightweight node..."
download_binary() {
	curl --proto '=https' --proto-redir '=https' --tlsv1.2 --fail --location "${curl_progress[@]}" \
		--connect-timeout 15 --max-time 180 "$@" \
		--max-filesize 134217728 \
		-o "${temporary_dir}/${binary_name}" "$release_download"
}
release_download="${release_base}/${binary_name}"
if [ "$manifest_source" = mirror ]; then
	download_binary --retry 3 --retry-delay 5 --retry-max-time 600 || {
		echo "KPanel node download failed; check access to gh.kejilion.pro and retry." >&2
		exit 1
	}
elif ! download_binary --retry 1 --retry-delay 2 --retry-max-time 200; then
	# github.com answered but its release CDN did not. The versioned URL through
	# the mirror keeps the binary bound to the manifest's release.
	[ "$quiet" = true ] || echo "GitHub release download is unreachable; using the gh.kejilion.pro mirror..."
	release_download="${mirror_prefix}${release_base}/${binary_name}"
	download_binary --retry 3 --retry-delay 5 --retry-max-time 600 || {
		echo "KPanel node download failed; check access to GitHub release downloads or gh.kejilion.pro and retry." >&2
		exit 1
	}
fi
update_error=checksum
actual="$(sha256sum "${temporary_dir}/${binary_name}" | awk '{print $1}')"
[ "$actual" = "$expected" ] || {
	echo "release checksum verification failed" >&2
	exit 1
}
chmod 0755 "${temporary_dir}/${binary_name}"
update_error=protocol
version_output="$("${temporary_dir}/${binary_name}" version)"
printf '%s\n' "$version_output" | grep -Eq '^[^[:space:]]+ light-v1$' || {
	echo "release binary protocol is invalid" >&2
	exit 1
}

update_error=version
candidate_version="${version_output% light-v1}"
installed_version="$candidate_version"
if [ -f "$binary_path" ]; then
	installed_output="$("$binary_path" version)" || {
		echo "installed node version could not be read; keeping the current binary" >&2
		exit 1
	}
	printf '%s\n' "$installed_output" | grep -Eq '^[^[:space:]]+ light-v1$' || {
		echo "installed node version is invalid; keeping the current binary" >&2
		exit 1
	}
	installed_version="${installed_output% light-v1}"
fi
if kpanel_node_version_is_older "$candidate_version" "$installed_version"; then
	echo "release would downgrade the installed node; keeping the current binary" >&2
	exit 1
else
	version_check=$?
	[ "$version_check" = 1 ] || {
		echo "node release version is invalid; keeping the current binary" >&2
		exit 1
	}
fi

update_error=internal
install -o root -g root -m 0755 "${temporary_dir}/${binary_name}" "${binary_path}.new"
had_previous=false
if [ -f "$binary_path" ]; then
	cp -p -- "$binary_path" "${binary_path}.previous"
	had_previous=true
fi
mv -f -- "${binary_path}.new" "$binary_path"

if [ "$restart_required" = "true" ] && ! restart_services; then
	if [ "$had_previous" = "true" ] && [ -f "${binary_path}.previous" ]; then
		mv -f -- "${binary_path}.previous" "$binary_path"
		if ! restart_services; then
			update_error=rollback
			echo "KPanel lightweight node rollback restored the binary but service recovery failed." >&2
			exit 1
		fi
		update_result=rolled_back; update_error=restart
		echo "KPanel lightweight node update failed and was rolled back." >&2
	else
		echo "KPanel lightweight node update failed; no previous binary is available." >&2
	fi
	exit 1
fi
rm -f -- "${binary_path}.previous"
update_result=updated; update_error=""
[ "$quiet" = true ] || echo "KPanel lightweight node update completed: ${version_output}"
KPANEL_NODE_UPDATE
	if ! chmod 0755 "$updater_temporary" || ! mv -f -- "$updater_temporary" "$KPANEL_NODE_UPDATER"; then
		rm -f -- "$updater_temporary"
		return 1
	fi
}

kpanel_node_write_openrc_units() {
	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node" <<'KPANEL_NODE_OPENRC_SERVICE'
#!/sbin/openrc-run

name="KPanel Lightweight Monitoring Node"
description="Low-privilege telemetry service for KPanel"
command="/usr/local/lib/kejilion-node/kejilion-node"
command_args="run --config /etc/kejilion-node/node.json"
command_user="kejilion-node:kejilion-node"
directory="/"
pidfile="/run/kejilion-node/kejilion-node.pid"
supervisor="supervise-daemon"
respawn_delay=15
respawn_max=0
retry="TERM/30/KILL/5"
stopgroup=true
umask=0077
output_logger="logger -t kejilion-node"
error_logger="logger -t kejilion-node"
no_new_privs=true

depend() {
	need localmount
	use net logger
	after kejilion-node-terminal
}

start_pre() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	checkpath --directory --mode 0750 --owner root:root /run/kejilion-node
}
KPANEL_NODE_OPENRC_SERVICE

	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal" <<'KPANEL_NODE_OPENRC_TERMINAL_SERVICE'
#!/sbin/openrc-run

name="KPanel Lightweight Node Root PTY Broker"
description="Privileged terminal broker for KPanel lightweight node"
command="/usr/local/lib/kejilion-node/kejilion-node"
command_args="terminal-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json"
command_user="root:root"
directory="/"
pidfile="/run/kejilion-node/kejilion-node-terminal.pid"
supervisor="supervise-daemon"
respawn_delay=5
respawn_max=0
retry="TERM/30/KILL/5"
stopgroup=true
umask=0077
output_logger="logger -t kejilion-node-terminal"
error_logger="logger -t kejilion-node-terminal"

depend() {
	need localmount
	use net logger
}

start_pre() {
	[ -f /etc/kejilion-node/node.json ] && [ -f /etc/kejilion-node/terminal.json ] || return 1
	checkpath --directory --mode 0750 --owner root:root /run/kejilion-node
}
KPANEL_NODE_OPENRC_TERMINAL_SERVICE

	cat >"$KPANEL_NODE_SSH_LOGIN_SERVICE" <<'KPANEL_NODE_OPENRC_SSH_LOGIN_SERVICE'
#!/sbin/openrc-run

name="KPanel SSH Login Event Collector"
description="SSH login event collector for KPanel lightweight node"
command="/usr/local/lib/kejilion-node/kejilion-node"
command_args="ssh-login-broker --output /run/kejilion-node-ssh/ssh-login.json"
command_user="root:kejilion-node"
directory="/"
pidfile="/run/kejilion-node/kejilion-node-ssh-login.pid"
supervisor="supervise-daemon"
respawn_delay=15
respawn_max=0
retry="TERM/30/KILL/5"
stopgroup=true
umask=0027
output_logger="logger -t kejilion-node-ssh-login"
error_logger="logger -t kejilion-node-ssh-login"
no_new_privs=true

depend() {
	need localmount
	use logger
	after sshd dropbear
}

start_pre() {
	checkpath --directory --mode 0750 --owner root:root /run/kejilion-node
	checkpath --directory --mode 0750 --owner root:kejilion-node /run/kejilion-node-ssh
}
KPANEL_NODE_OPENRC_SSH_LOGIN_SERVICE

	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file" <<'KPANEL_NODE_OPENRC_FILE_SERVICE'
#!/sbin/openrc-run

name="KPanel Lightweight Node File Manager"
description="Privileged file broker for KPanel lightweight node"
command="/usr/local/lib/kejilion-node/kejilion-node"
command_args="file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json"
command_user="root:root"
directory="/"
pidfile="/run/kejilion-node/kejilion-node-file.pid"
supervisor="supervise-daemon"
respawn_delay=15
respawn_max=0
retry="TERM/30/KILL/5"
stopgroup=true
umask=0077
output_logger="logger -t kejilion-node-file"
error_logger="logger -t kejilion-node-file"
no_new_privs=true

depend() {
	need localmount
	use net logger
}

start_pre() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	checkpath --directory --mode 0750 --owner root:root /run/kejilion-node
}
KPANEL_NODE_OPENRC_FILE_SERVICE

	cat >"$KPANEL_NODE_UPDATE_PERIODIC" <<'KPANEL_NODE_OPENRC_UPDATE'
#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
random_value="$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d ' ' || true)"
case "$random_value" in *[!0-9]*|'') random_value=0 ;; esac
sleep "$((random_value % 901))"
exec /usr/local/lib/kejilion-node/update.sh update
KPANEL_NODE_OPENRC_UPDATE

	chmod 0755 "${KPANEL_NODE_OPENRC_DIR}/kejilion-node" \
		"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal" \
		"$KPANEL_NODE_SSH_LOGIN_SERVICE" \
		"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file" \
		"$KPANEL_NODE_UPDATE_PERIODIC"
}

kpanel_node_write_procd_units() {
	local path
	# Every privileged destination is fixed and in a root-owned, non-writable
	# directory. Reject linked or custom-owned files before opening a heredoc.
	for path in "$KPANEL_NODE_OPENRC_DIR" "$KPANEL_NODE_HOME" "$KPANEL_NODE_CONFIG_DIR"; do
		[ -d "$path" ] && kpanel_node_procd_trusted_path "$path" || return 1
	done
	for path in "${KPANEL_NODE_OPENRC_DIR}/kejilion-node" "${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal" \
		"$KPANEL_NODE_SSH_LOGIN_SERVICE" "${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file" "$KPANEL_NODE_UPDATE_CRON"; do
		if [ -e "$path" ] || [ -L "$path" ]; then
			[ -f "$path" ] && kpanel_node_procd_trusted_path "$path" && [ "$(stat -c '%h' "$path")" = 1 ] || return 1
		fi
	done
	path="${KPANEL_NODE_CONFIG_DIR}/state"
	[ ! -L "$path" ] || return 1
	if [ -e "$path" ]; then
		[ -d "$path" ] && [ "$(stat -c '%u:%g:%a' "$path")" = 0:0:700 ] || return 1
	else
		"$KPANEL_NODE_INSTALL_BIN" -d -o root -g root -m 0700 "$path" || return 1
	fi
	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node" <<'KPANEL_NODE_PROCD_SERVICE'
#!/bin/sh /etc/rc.common
# KPanel managed procd service
USE_PROCD=1
START=95
STOP=10

start_service() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	procd_open_instance main
	procd_set_param command /bin/sh -c 'umask 077; exec /usr/local/lib/kejilion-node/kejilion-node run --config /etc/kejilion-node/node.json'
	procd_set_param user kejilion-node
	procd_set_param group kejilion-node
	procd_set_param respawn 3600 15 0
	procd_set_param term_timeout 30
	procd_set_param stdout 1
	procd_set_param stderr 1
	grep -q no_new_privs /lib/functions/procd.sh && procd_set_param no_new_privs 1
	procd_close_instance
}
KPANEL_NODE_PROCD_SERVICE

	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal" <<'KPANEL_NODE_PROCD_TERMINAL_SERVICE'
#!/bin/sh /etc/rc.common
# KPanel managed procd service
USE_PROCD=1
START=95
STOP=10

start_service() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	[ -f /etc/kejilion-node/terminal.json ] || return 1
	procd_open_instance main
	procd_set_param command /bin/sh -c 'umask 077; exec /usr/local/lib/kejilion-node/kejilion-node terminal-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json'
	procd_set_param user root
	procd_set_param group root
	procd_set_param respawn 3600 5 0
	procd_set_param term_timeout 30
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_close_instance
}
KPANEL_NODE_PROCD_TERMINAL_SERVICE

	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-ssh-login" <<'KPANEL_NODE_PROCD_SSH_LOGIN_SERVICE'
#!/bin/sh /etc/rc.common
# KPanel managed procd service
USE_PROCD=1
START=95
STOP=10

start_service() {
	[ ! -L /run/kejilion-node-ssh ] || return 1
	if [ -e /run/kejilion-node-ssh ]; then
		[ -d /run/kejilion-node-ssh ] && [ "$(stat -c '%u:%a' /run/kejilion-node-ssh)" = 0:750 ] || return 1
	fi
	command install -d -o root -g kejilion-node -m 0750 /run/kejilion-node-ssh || return 1
	procd_open_instance main
	procd_set_param command /bin/sh -c 'umask 027; exec /usr/local/lib/kejilion-node/kejilion-node ssh-login-broker --output /run/kejilion-node-ssh/ssh-login.json'
	procd_set_param user root
	procd_set_param group kejilion-node
	procd_set_param respawn 3600 15 0
	procd_set_param term_timeout 30
	procd_set_param stdout 1
	procd_set_param stderr 1
	grep -q no_new_privs /lib/functions/procd.sh && procd_set_param no_new_privs 1
	procd_close_instance
}
KPANEL_NODE_PROCD_SSH_LOGIN_SERVICE

	cat >"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file" <<'KPANEL_NODE_PROCD_FILE_SERVICE'
#!/bin/sh /etc/rc.common
# KPanel managed procd service
USE_PROCD=1
START=95
STOP=10

start_service() {
	[ -f /etc/kejilion-node/node.json ] || return 1
	procd_open_instance main
	procd_set_param command /bin/sh -c 'umask 077; exec /usr/local/lib/kejilion-node/kejilion-node file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json'
	procd_set_param user root
	procd_set_param group root
	procd_set_param respawn 3600 15 0
	procd_set_param term_timeout 30
	procd_set_param stdout 1
	procd_set_param stderr 1
	grep -q no_new_privs /lib/functions/procd.sh && procd_set_param no_new_privs 1
	procd_close_instance
}
KPANEL_NODE_PROCD_FILE_SERVICE

	cat >"$KPANEL_NODE_UPDATE_CRON" <<'KPANEL_NODE_PROCD_UPDATE'
#!/bin/sh
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077
random_value="$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d ' ' || true)"
case "$random_value" in *[!0-9]*|'') random_value=0 ;; esac
sleep "$((random_value % 901))"
exec /usr/local/lib/kejilion-node/update.sh update
KPANEL_NODE_PROCD_UPDATE
	chmod 0755 "${KPANEL_NODE_OPENRC_DIR}/kejilion-node" \
		"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal" "$KPANEL_NODE_SSH_LOGIN_SERVICE" \
		"${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file" "$KPANEL_NODE_UPDATE_CRON"
}

kpanel_node_write_units() {
	if [ "$KPANEL_NODE_INIT_SYSTEM" = procd ]; then
		kpanel_node_write_procd_units
		return
	fi
	if [ "$KPANEL_NODE_INIT_SYSTEM" = openrc ]; then
		kpanel_node_write_openrc_units
		return
	fi
	cat >/etc/systemd/system/kejilion-node.service <<'KPANEL_NODE_SERVICE'
[Unit]
Description=KPanel Lightweight Monitoring Node
Wants=kejilion-node-terminal.service
After=kejilion-node-terminal.service network-online.target
Wants=network-online.target

[Service]
Type=simple
User=kejilion-node
Group=kejilion-node
ExecStart=/usr/local/lib/kejilion-node/kejilion-node run --config /etc/kejilion-node/node.json
Restart=on-failure
RestartSec=15s
NoNewPrivileges=true
PrivateTmp=true
PrivateDevices=true
ProtectSystem=strict
ProtectHome=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
RestrictSUIDSGID=true
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictRealtime=true
RestrictNamespaces=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
SystemCallArchitectures=native
CapabilityBoundingSet=
AmbientCapabilities=
UMask=0077

[Install]
WantedBy=multi-user.target
KPANEL_NODE_SERVICE

	cat >/etc/systemd/system/kejilion-node-terminal.service <<'KPANEL_NODE_TERMINAL_SERVICE'
[Unit]
Description=KPanel Lightweight Node Root PTY Broker
ConditionPathExists=/etc/kejilion-node/terminal.json
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Group=root
ExecStart=/usr/local/lib/kejilion-node/kejilion-node terminal-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json
Restart=on-failure
RestartSec=5s
PrivateTmp=true
PrivateDevices=false
ProtectSystem=false
ProtectHome=false
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
RestrictSUIDSGID=true
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictRealtime=true
RestrictNamespaces=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
SystemCallArchitectures=native
NoNewPrivileges=false
UMask=0077

[Install]
WantedBy=multi-user.target
KPANEL_NODE_TERMINAL_SERVICE

	cat >"$KPANEL_NODE_SSH_LOGIN_SERVICE" <<'KPANEL_NODE_SSH_LOGIN_SERVICE'
[Unit]
Description=KPanel SSH Login Event Collector
After=systemd-journald.service
Wants=systemd-journald.service

[Service]
Type=simple
User=root
Group=kejilion-node
ExecStart=/usr/local/lib/kejilion-node/kejilion-node ssh-login-broker --output /run/kejilion-node-ssh/ssh-login.json
RuntimeDirectory=kejilion-node-ssh
RuntimeDirectoryMode=0750
Restart=always
RestartSec=15s
NoNewPrivileges=true
PrivateTmp=true
PrivateDevices=true
ProtectSystem=strict
ProtectHome=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
RestrictSUIDSGID=true
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictRealtime=true
RestrictNamespaces=true
RestrictAddressFamilies=AF_UNIX
SystemCallArchitectures=native
CapabilityBoundingSet=CAP_DAC_READ_SEARCH
AmbientCapabilities=CAP_DAC_READ_SEARCH
ReadWritePaths=/run/kejilion-node-ssh
UMask=0027

[Install]
WantedBy=multi-user.target
KPANEL_NODE_SSH_LOGIN_SERVICE

	cat >/etc/systemd/system/kejilion-node-file.service <<'KPANEL_NODE_FILE_SERVICE'
[Unit]
Description=KPanel Lightweight Node File Manager
After=network-online.target
Wants=network-online.target
ConditionPathExists=/etc/kejilion-node/node.json

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=/
ExecStart=/usr/local/lib/kejilion-node/kejilion-node file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json
Restart=on-failure
RestartSec=15s
NoNewPrivileges=true
PrivateTmp=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectKernelLogs=true
ProtectControlGroups=true
ProtectClock=true
LockPersonality=true
MemoryDenyWriteExecute=true
RestrictRealtime=true
RestrictNamespaces=true
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
SystemCallArchitectures=native
UMask=0077

[Install]
WantedBy=multi-user.target
KPANEL_NODE_FILE_SERVICE

	cat >/etc/systemd/system/kejilion-node-update.service <<'KPANEL_NODE_UPDATE_SERVICE'
[Unit]
Description=Update KPanel Lightweight Monitoring Node
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/kejilion-node/update.sh update
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
UMask=0077
KPANEL_NODE_UPDATE_SERVICE

	cat >/etc/systemd/system/kejilion-node-update.timer <<'KPANEL_NODE_UPDATE_TIMER'
[Unit]
Description=Check KPanel Lightweight Monitoring Node Updates

[Timer]
OnBootSec=15min
OnUnitInactiveSec=1h
RandomizedDelaySec=15min
Persistent=true

[Install]
WantedBy=timers.target
KPANEL_NODE_UPDATE_TIMER
	chmod 0644 /etc/systemd/system/kejilion-node.service \
		/etc/systemd/system/kejilion-node-terminal.service \
		"$KPANEL_NODE_SSH_LOGIN_SERVICE" \
		/etc/systemd/system/kejilion-node-file.service \
		/etc/systemd/system/kejilion-node-update.service \
		/etc/systemd/system/kejilion-node-update.timer
}

local_app_config_trusted() {
	local name="$1" path mode
	case "$name" in
		""|[!A-Za-z0-9]*|*[!A-Za-z0-9_.-]*) return 1 ;;
	esac
	path="$HOME/apps-local/${name}.conf"
	[[ ! -L "$HOME/apps-local" && -f "$path" && ! -L "$path" && -O "$path" ]] || return 1
	mode=$(stat -c '%a' -- "$path" 2>/dev/null) || return 1
	[ $((8#$mode & 8#022)) -eq 0 ]
}

resolve_app_config() {
	local name="$1" local_only=0
	case "$name" in
		local:*) name="${name#local:}"; local_only=1 ;;
	esac
	case "$name" in
		""|[!A-Za-z0-9]*|*[!A-Za-z0-9_.-]*) return 1 ;;
	esac
	[[ ! -L "$HOME/apps" && ! -L "$HOME/apps/${name}.conf" ]] || return 1
	if [ -f "$HOME/apps/${name}.conf" ]; then
		if [ "$local_only" = 1 ]; then
			echo -e "${gl_hong}错误: ${gl_bai}${name} 与官方应用同名，本地配置已忽略" >&2
			return 1
		fi
		printf '%s\n' "$HOME/apps/${name}.conf"
		return 0
	fi
	if local_app_config_trusted "$name"; then
		printf '%s\n' "$HOME/apps-local/${name}.conf"
		return 0
	fi
	if [ -e "$HOME/apps-local/${name}.conf" ]; then
		echo -e "${gl_hong}错误: ${gl_bai}~/apps-local/${name}.conf 须为当前用户所有且不可被组或他人写入 (chmod 644)" >&2
	fi
	return 1
}

linux_panel() {
	kj_require app_market || return 1
	local sub_choice="${1:-}" from_menu=0
	clear
	cd ~ || return 1
	echo -e "${gl_kjlan}正在更新应用列表请稍等……${gl_bai}"
	refresh_apps_catalog || return 1
	while true; do
		if [ -z "$sub_choice" ]; then
			from_menu=1
			kj_app_menu_prompt || return 1
		fi
		local app_id app_size docker_use docker_passwd
		local -a builtin_docker_args
		case $sub_choice in
	  1|bt|baota)
		kj_builtin_app 1 install_panel ;;
	  2|aapanel)
		kj_builtin_app 2 install_panel ;;
	  3|1p|1panel)
		kj_builtin_app 3 install_panel ;;
	  4|npm)
		local docker_name="npm"; local docker_img="jc21/nginx-proxy-manager:latest"; local docker_port="81"; kj_builtin_app 4 docker_app ;;
	  5|openlist)
		local docker_name="openlist"; local docker_img="openlistteam/openlist:latest-aria2"; local docker_port="5244"; kj_builtin_app 5 docker_app ;;
	  6|webtop-ubuntu)
		local docker_name="webtop-ubuntu"; local docker_img="lscr.io/linuxserver/webtop:ubuntu-kde"; local docker_port="3006"; kj_builtin_app 6 docker_app ;;
	  7|nezha)
		local docker_name="nezha-dashboard"; local docker_port="8008"; kj_builtin_app 7 custom ;;
	  8|qb|QB)
		local docker_name="qbittorrent"; local docker_img="lscr.io/linuxserver/qbittorrent:latest"; local docker_port="8081"; kj_builtin_app 8 docker_app ;;
	  9|mail)
		local docker_name="“mailserver”"; kj_builtin_app 9 custom ;;
	  10|rocketchat)
		local docker_name="rocketchat"; local docker_port="3897"; kj_builtin_app 10 docker_app_plus ;;
	  11|zentao)
		local docker_name="zentao-server"; local docker_img="idoop/zentao:latest"; local docker_port="82"; kj_builtin_app 11 docker_app ;;
	  12|qinglong)
		local docker_name="qinglong"; local docker_img="whyour/qinglong:latest"; local docker_port="5700"; kj_builtin_app 12 docker_app ;;
	  13|cloudreve)
		local docker_name="cloudreve"; local docker_port="5212"; kj_builtin_app 13 docker_app_plus ;;
	  14|easyimage)
		local docker_name="easyimage"; local docker_img="ddsderek/easyimage:latest"; local docker_port="8014"; kj_builtin_app 14 docker_app ;;
	  15|emby)
		local docker_name="emby"; local docker_img="linuxserver/emby:latest"; local docker_port="8015"; kj_builtin_app 15 docker_app ;;
	  16|looking)
		local docker_name="looking-glass"; local docker_img="wikihostinc/looking-glass-server"; local docker_port="8016"; kj_builtin_app 16 docker_app ;;
	  17|adguardhome)
		local docker_name="adguardhome"; local docker_img="adguard/adguardhome"; local docker_port="8017"; kj_builtin_app 17 docker_app ;;
	  18|onlyoffice)
		local docker_name="onlyoffice"; local docker_img="onlyoffice/documentserver"; local docker_port="8018"; kj_builtin_app 18 docker_app ;;
	  19|safeline)
		local docker_name="safeline-mgt"; local docker_port="9443"; kj_builtin_app 19 custom ;;
	  20|portainer)
		local docker_name="portainer"; local docker_img="portainer/portainer"; local docker_port="8020"; kj_builtin_app 20 docker_app ;;
	  21|vscode)
		local docker_name="vscode-web"; local docker_img="codercom/code-server"; local docker_port="8021"; kj_builtin_app 21 docker_app ;;
	  22|uptime-kuma)
		local docker_name="uptime-kuma"; local docker_img="louislam/uptime-kuma:latest"; local docker_port="8022"; kj_builtin_app 22 docker_app ;;
	  23|memos)
		local docker_name="memos"; local docker_img="neosmemo/memos:stable"; local docker_port="8023"; kj_builtin_app 23 docker_app ;;
	  24|webtop)
		local docker_name="webtop"; local docker_img="lscr.io/linuxserver/webtop:latest"; local docker_port="8024"; kj_builtin_app 24 docker_app ;;
	  25|nextcloud)
		local docker_name="nextcloud"; local docker_img="nextcloud:latest"; local docker_port="8025"; kj_builtin_app 25 docker_app ;;
	  26|qd)
		local docker_name="qd"; local docker_img="qdtoday/qd:latest"; local docker_port="8026"; kj_builtin_app 26 docker_app ;;
	  27|dockge)
		local docker_name="dockge"; local docker_img="louislam/dockge:latest"; local docker_port="8027"; kj_builtin_app 27 docker_app ;;
	  28|speedtest)
		local docker_name="speedtest"; local docker_img="ghcr.io/librespeed/speedtest"; local docker_port="8028"; kj_builtin_app 28 docker_app ;;
	  29|searxng)
		local docker_name="searxng"; local docker_img="searxng/searxng"; local docker_port="8029"; kj_builtin_app 29 docker_app ;;
	  30|photoprism)
		local docker_name="photoprism"; local docker_img="photoprism/photoprism:latest"; local docker_port="8030"; kj_builtin_app 30 docker_app ;;
	  31|s-pdf)
		local docker_name="s-pdf"; local docker_img="frooodle/s-pdf:latest"; local docker_port="8031"; kj_builtin_app 31 docker_app ;;
	  32|drawio)
		local docker_name="drawio"; local docker_img="jgraph/drawio"; local docker_port="8032"; kj_builtin_app 32 docker_app ;;
	  33|sun-panel)
		local docker_name="sun-panel"; local docker_img="hslr/sun-panel"; local docker_port="8033"; kj_builtin_app 33 docker_app ;;
	  34|pingvin-share)
		local docker_name="pingvin-share"; local docker_img="stonith404/pingvin-share"; local docker_port="8034"; kj_builtin_app 34 docker_app ;;
	  35|moments)
		local docker_name="moments"; local docker_img="kingwrcy/moments:latest"; local docker_port="8035"; kj_builtin_app 35 docker_app ;;
	  36|lobe-chat)
		local docker_name="lobe-chat"; local docker_img="lobehub/lobe-chat:latest"; local docker_port="8036"; kj_builtin_app 36 docker_app ;;
	  37|myip)
		local docker_name="myip"; local docker_img="jason5ng32/myip:latest"; local docker_port="8037"; kj_builtin_app 37 docker_app ;;
	  38|xiaoya)
		kj_builtin_app 38 custom ;;
	  39|bililive)
		local docker_name="bililive-go"; local docker_img="chigusa/bililive-go"; local docker_port="8039"; kj_builtin_app 39 docker_app ;;
	  40|webssh)
		local docker_name="webssh"; local docker_img="jrohy/webssh"; local docker_port="8040"; kj_builtin_app 40 docker_app ;;
	  41|haozi|acepanel)
		kj_builtin_app 41 install_panel ;;
	  42|nexterm)
		local docker_name="nexterm"; local docker_img="germannewsmaker/nexterm:latest"; local docker_port="8042"; kj_builtin_app 42 docker_app ;;
	  43|hbbs)
		local docker_name="hbbs"; local docker_img="rustdesk/rustdesk-server"; local docker_port="0000"; kj_builtin_app 43 docker_app ;;
	  44|hbbr)
		local docker_name="hbbr"; local docker_img="rustdesk/rustdesk-server"; local docker_port="0000"; kj_builtin_app 44 docker_app ;;
	  45|registry)
		local docker_name="registry"; local docker_img="registry:2"; local docker_port="8045"; kj_builtin_app 45 docker_app ;;
	  46|ghproxy)
		local docker_name="ghproxy"; local docker_img="wjqserver/ghproxy:latest"; local docker_port="8046"; kj_builtin_app 46 docker_app ;;
	  47|prometheus|grafana)
		local docker_name="grafana"; local docker_port="8047"; kj_builtin_app 47 docker_app_plus ;;
	  48|node-exporter)
		local docker_name="node-exporter"; local docker_img="prom/node-exporter"; local docker_port="8048"; kj_builtin_app 48 docker_app ;;
	  49|cadvisor)
		local docker_name="cadvisor"; local docker_img="gcr.io/cadvisor/cadvisor:latest"; local docker_port="8049"; kj_builtin_app 49 docker_app ;;
	  50|changedetection)
		local docker_name="changedetection"; local docker_img="dgtlmoon/changedetection.io:latest"; local docker_port="8050"; kj_builtin_app 50 docker_app ;;
	  51|pve)
		kj_builtin_app 51 custom ;;
	  52|dpanel)
		local docker_name="dpanel"; local docker_img="dpanel/dpanel:lite"; local docker_port="8052"; kj_builtin_app 52 docker_app ;;
	  53|llama3)
		local docker_name="ollama"; local docker_img="ghcr.io/open-webui/open-webui:ollama"; local docker_port="8053"; kj_builtin_app 53 docker_app ;;
	  54|amh)
		kj_builtin_app 54 install_panel ;;
	  55|frps)
		kj_builtin_app 55 custom ;;
	  56|frpc)
		kj_builtin_app 56 custom ;;
	  57|deepseek)
		local docker_name="ollama"; local docker_img="ghcr.io/open-webui/open-webui:ollama"; local docker_port="8053"; kj_builtin_app 57 docker_app ;;
	  58|dify)
		local docker_name="docker-nginx-1"; local docker_port="8058"; kj_builtin_app 58 docker_app_plus ;;
	  59|new-api)
		local docker_name="new-api"; local docker_port="8059"; kj_builtin_app 59 docker_app_plus ;;
	  60|jms)
		local docker_name="jms_web"; local docker_port="8060"; kj_builtin_app 60 docker_app_plus ;;
	  61|libretranslate)
		local docker_name="libretranslate"; local docker_img="libretranslate/libretranslate:latest"; local docker_port="8061"; kj_builtin_app 61 docker_app ;;
	  62|ragflow)
		local docker_name="ragflow-server"; local docker_port="8062"; kj_builtin_app 62 docker_app_plus ;;
	  63|open-webui)
		local docker_name="open-webui"; local docker_img="ghcr.io/open-webui/open-webui:main"; local docker_port="8063"; kj_builtin_app 63 docker_app ;;
	  64|it-tools)
		local docker_name="it-tools"; local docker_img="corentinth/it-tools:latest"; local docker_port="8064"; kj_builtin_app 64 docker_app ;;
	  65|n8n)
		local docker_name="n8n"; local docker_img="docker.n8n.io/n8nio/n8n"; local docker_port="8065"; kj_builtin_app 65 docker_app ;;
	  66|yt)
		kj_builtin_app 66 custom ;;
	  67|ddns)
		local docker_name="ddns-go"; local docker_img="jeessy/ddns-go"; local docker_port="8067"; kj_builtin_app 67 docker_app ;;
	  68|allinssl)
		local docker_name="allinssl"; local docker_img="allinssl/allinssl:latest"; local docker_port="8068"; kj_builtin_app 68 docker_app ;;
	  69|sftpgo)
		local docker_name="sftpgo"; local docker_img="drakkan/sftpgo:latest"; local docker_port="8069"; kj_builtin_app 69 docker_app ;;
	  70|astrbot)
		local docker_name="astrbot"; local docker_img="soulter/astrbot:latest"; local docker_port="8070"; kj_builtin_app 70 docker_app ;;
	  71|navidrome)
		local docker_name="navidrome"; local docker_img="deluan/navidrome:latest"; local docker_port="8071"; kj_builtin_app 71 docker_app ;;
	  72|bitwarden)
		local docker_name="bitwarden"; local docker_img="vaultwarden/server"; local docker_port="8072"; kj_builtin_app 72 docker_app ;;
	  73|libretv)
		local docker_name="libretv"; local docker_img="bestzwei/libretv:latest"; local docker_port="8073"; kj_builtin_app 73 docker_app ;;
	  74|moontv)
		local docker_name="moontv-core"; local docker_port="8074"; kj_builtin_app 74 docker_app_plus ;;
	  75|melody)
		local docker_name="melody"; local docker_img="foamzou/melody:latest"; local docker_port="8075"; kj_builtin_app 75 docker_app ;;
	  76|dosgame)
		local docker_name="dosgame"; local docker_img="oldiy/dosgame-web-docker:latest"; local docker_port="8076"; kj_builtin_app 76 docker_app ;;
	  77|xunlei)
		local docker_name="xunlei"; local docker_img="cnk3x/xunlei"; local docker_port="8077"; kj_builtin_app 77 docker_app ;;
	  78|PandaWiki)
		local docker_name="panda-wiki-nginx"; local docker_port="2443"; kj_builtin_app 78 docker_app_plus ;;
	  79|beszel)
		local docker_name="beszel"; local docker_img="henrygd/beszel"; local docker_port="8079"; kj_builtin_app 79 docker_app ;;
	  80|linkwarden)
		local docker_name="linkwarden-linkwarden-1"; local docker_port="8080"; kj_builtin_app 80 docker_app_plus ;;
	  81|jitsi)
		local docker_name="jitsi"; local docker_app_service="jitsi-web-1"; local docker_port="8081"; kj_builtin_app 81 docker_app_plus ;;
	  82|gpt-load)
		local docker_name="gpt-load"; local docker_img="tbphp/gpt-load:latest"; local docker_port="8082"; kj_builtin_app 82 docker_app ;;
	  83|komari)
		local docker_name="komari"; local docker_img="ghcr.io/komari-monitor/komari:latest"; local docker_port="8083"; kj_builtin_app 83 docker_app ;;
	  84|wallos)
		local docker_name="wallos"; local docker_img="bellamy/wallos:latest"; local docker_port="8084"; kj_builtin_app 84 docker_app ;;
	  85|immich)
		local docker_name="immich_server"; local docker_port="8085"; kj_builtin_app 85 docker_app_plus ;;
	  86|jellyfin)
		local docker_name="jellyfin"; local docker_img="jellyfin/jellyfin"; local docker_port="8086"; kj_builtin_app 86 docker_app ;;
	  87|synctv)
		local docker_name="synctv"; local docker_img="synctvorg/synctv"; local docker_port="8087"; kj_builtin_app 87 docker_app ;;
	  88|owncast)
		local docker_name="owncast"; local docker_img="owncast/owncast:latest"; local docker_port="8088"; kj_builtin_app 88 docker_app ;;
	  89|file-code-box)
		local docker_name="file-code-box"; local docker_img="lanol/filecodebox:latest"; local docker_port="8089"; kj_builtin_app 89 docker_app ;;
	  90|matrix)
		local docker_name="matrix"; local docker_img="matrixdotorg/synapse:latest"; local docker_port="8090"; kj_builtin_app 90 docker_app ;;
	  91|gitea)
		local docker_name="gitea"; local docker_port="8091"; kj_builtin_app 91 docker_app_plus ;;
	  92|filebrowser)
		local docker_name="filebrowser"; local docker_img="hurlenko/filebrowser"; local docker_port="8092"; kj_builtin_app 92 docker_app ;;
	  93|dufs)
		local docker_name="dufs"; local docker_img="sigoden/dufs"; local docker_port="8093"; kj_builtin_app 93 docker_app ;;
	  94|gopeed)
		local docker_name="gopeed"; local docker_img="liwei2633/gopeed"; local docker_port="8094"; kj_builtin_app 94 docker_app ;;
	  95|paperless)
		local docker_name="paperless-webserver-1"; local docker_port="8095"; kj_builtin_app 95 docker_app_plus ;;
	  96|2fauth)
		local docker_name="2fauth"; local docker_port="8096"; kj_builtin_app 96 docker_app_plus ;;
	  97|wgs)
		local docker_name="wireguard"; local docker_img="lscr.io/linuxserver/wireguard:latest"; local docker_port="8097"; kj_builtin_app 97 docker_app ;;
	  98|wgc)
		local docker_name="wireguardc"; local docker_img="kjlion/wireguard:alpine"; local docker_port="51820"; kj_builtin_app 98 docker_app ;;
	  99|dsm)
		local docker_name="dsm"; local docker_port="8099"; kj_builtin_app 99 docker_app_plus ;;
	  100|syncthing)
		local docker_name="syncthing"; local docker_img="syncthing/syncthing:latest"; local docker_port="8100"; kj_builtin_app 100 docker_app ;;
	  101|moneyprinterturbo)
		local docker_name="moneyprinterturbo"; local docker_port="8101"; kj_builtin_app 101 docker_app_plus ;;
	  102|vocechat)
		local docker_name="vocechat-server"; local docker_img="privoce/vocechat-server:latest"; local docker_port="8102"; kj_builtin_app 102 docker_app ;;
	  103|umami)
		local docker_name="umami-umami-1"; local docker_port="8103"; kj_builtin_app 103 docker_app_plus ;;
	  104|nginx-stream)
		kj_builtin_app 104 custom ;;
	  105|siyuan)
		local docker_name="siyuan"; local docker_img="b3log/siyuan"; local docker_port="8105"; kj_builtin_app 105 docker_app ;;
	  106|drawnix)
		local docker_name="drawnix"; local docker_img="pubuzhixing/drawnix"; local docker_port="8106"; kj_builtin_app 106 docker_app ;;
	  107|pansou)
		local docker_name="pansou"; local docker_img="ghcr.io/fish2018/pansou-web"; local docker_port="8107"; kj_builtin_app 107 docker_app ;;
	  108|langbot)
		local docker_name="langbot_plugin_runtime"; local docker_port="8108"; kj_builtin_app 108 docker_app_plus ;;
	  109|zfile)
		local docker_name="zfile"; local docker_img="zhaojun1998/zfile:latest"; local docker_port="8109"; kj_builtin_app 109 docker_app ;;
	  110|karakeep)
		local docker_name="docker-web-1"; local docker_port="8110"; kj_builtin_app 110 docker_app_plus ;;
	  111|convertx)
		local docker_name="convertx"; local docker_img="ghcr.io/c4illin/convertx:latest"; local docker_port="8111"; kj_builtin_app 111 docker_app ;;
	  112|lucky)
		local docker_name="lucky"; local docker_img="gdy666/lucky:v2"; local docker_port="8112"; kj_builtin_app 112 docker_app ;;
	  113|firefox)
		local docker_name="firefox"; local docker_img="jlesage/firefox:latest"; local docker_port="8113"; kj_builtin_app 113 docker_app ;;
	  114|Moltbot|ClawdBot|moltbot|clawdbot|openclaw|OpenClaw)
		kj_builtin_app 114 custom ;;
	  115|hermes)
		kj_builtin_app 115 custom ;;
	  116|deepseek-harness|DeepSeek-Harness|dsh)
		kj_builtin_app 116 custom ;;
	  119|claude-code|claude)
		kj_builtin_app 119 custom ;;
	  120|codex)
		kj_builtin_app 120 custom ;;
	  121|opencode|OpenCode)
		kj_builtin_app 121 custom ;;
	  122|antigravity-cli|agy)
		kj_builtin_app 122 custom ;;
	  123|cursor|cursor-cli|cursor-agent)
		kj_builtin_app 123 custom ;;
	  117|99cdn)
		kj_builtin_app 117 install_panel ;;
	  118|99dns)
		kj_builtin_app 118 install_panel ;;
	  b)
		kj_builtin_app b ;;
	  r)
		kj_builtin_app r ;;
	  0)
		kejilion ;;
	  *)
		kj_app_dispatch_external "$sub_choice" "$from_menu" ;;
		esac
		local app_action_status=$?
		if [ "${KJ_APP_NONINTERACTIVE:-}" = "1" ] || [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
			return "$app_action_status"
		fi
		break_end
		sub_choice=""
	done
}

kpanel_menu() {
	declare -F refresh_apps_catalog >/dev/null 2>&1 || kj_require app_market || return 1
	clear
	cd ~ || return 1
	echo -e "${gl_kjlan}正在更新应用列表请稍等……${gl_bai}"
	refresh_apps_catalog || return 1

	local custom_app app_action_status=0
	if custom_app=$(resolve_app_config "kpanel"); then
		if [ "${KJ_APP_CONCURRENCY:-}" = "1" ]; then
			kpanel_app_source_config "$custom_app" || app_action_status=$?
		else
			. "$custom_app" || app_action_status=$?
		fi
		cd ~ || true
		return "$app_action_status"
	else
		echo -e "${gl_hong}错误: 未找到编号为 kpanel 的应用配置${gl_bai}"
		return 1
	fi
}

linux_work() { kj_require sys_menus && linux_work "$@"; }

kejilion_update_cron() (
	declare -F kpanel_system_resource_cron_capture >/dev/null 2>&1 || kj_require kpanel_common || return 1
	local region=${1:-} directory minute
	[[ -n ${cron_job:-} ]] || return 1
	case "$region" in CN|V6|default|"") ;; *) return 2 ;; esac
	umask 077
	directory=$(mktemp -d) || return 1
	trap 'rm -rf -- "$directory"' EXIT
	kpanel_system_resource_cron_capture "$directory/before" || return 1
	grep -vE "$cron_job" "$directory/before" > "$directory/after" || [[ $? == 1 ]] || return 1
	if [[ -n $region ]]; then
		[[ -x /usr/local/bin/k ]] || return 1
		minute=$(shuf -i 0-59 -n 1) || return 1
		echo "$minute 2 * * * /usr/local/bin/k --kejilion-auto-update $region # kejilion.sh" >> "$directory/after" || return 1
	fi
	cmp -s "$directory/before" "$directory/after" && return 0
	crontab "$directory/after" || return 1
	if ! crontab -l > "$directory/verify" || ! cmp -s "$directory/after" "$directory/verify"; then
		kpanel_system_resource_cron_restore "$directory/before" "$KPANEL_SYSTEM_RESOURCE_CRON_EXISTED" "$directory/verify" ||
			echo "恢复原定时任务失败，请检查 crontab" >&2
		return 1
	fi
)

kejilion_update() {

send_stats "脚本更新"
cd ~
while true; do
	clear
	echo "更新日志"
	echo "------------------------"
	echo "全部日志: ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/kejilion_sh_log.txt"
	echo "------------------------"

	curl -s --max-time 15 ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/kejilion_sh_log.txt | tail -n 30
	# 只下载前5行获取版本号，避免下载整个脚本
	local sh_v_new=$(curl -s --max-time 15 -r 0-200 ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/kejilion.sh | grep -o 'sh_v="[0-9.]*"' | head -1 | cut -d '"' -f 2)

	if [ -z "$sh_v_new" ]; then
		echo -e "${gl_hong}无法获取最新版本信息，请检查网络连接${gl_bai}"
	elif [ "$sh_v" = "$sh_v_new" ]; then
		echo -e "${gl_lv}你已经是最新版本！${gl_huang}v$sh_v${gl_bai}"
		send_stats "脚本已经最新了，无需更新"
	else
		echo "发现新版本！"
		echo -e "当前版本 v$sh_v        最新版本 ${gl_huang}v$sh_v_new${gl_bai}"
	fi


	local cron_job=' /usr/local/bin/k --kejilion-auto-update (CN|V6|default) # kejilion\.sh$| bash -c .*mktemp ~/kejilion_tmp\..*raw\.githubusercontent\.com/kejilion/sh/main/kejilion\.sh'
	if crontab -l 2>/dev/null | grep -Eq "$cron_job"; then
		echo "------------------------"
		echo -e "${gl_lv}自动更新已开启，每天凌晨2点脚本会自动更新！${gl_bai}"
	fi

	echo "------------------------"
	echo "1. 现在更新            2. 开启自动更新            3. 关闭自动更新"
	echo "------------------------"
	echo "0. 返回主菜单"
	echo "------------------------"
	read -e -p "请输入你的选择: " choice
	case "$choice" in
		1)
			clear
			local region="$canshu"
			if [[ $(curl -fsS --max-time 5 https://ipinfo.io/country) == CN ]]; then region=CN; fi
			if kejilion_update_script "$region"; then
				echo -e "${gl_lv}脚本已更新到最新版本！${gl_huang}v$sh_v_new${gl_bai}"
				send_stats "脚本已经最新$sh_v_new"
				break_end
				exec bash ~/kejilion.sh
			else
				echo -e "${gl_hong}更新失败，请检查下载、脚本校验和目录权限。${gl_bai}"
				send_stats "脚本更新失败"
				break_end 1
			fi
			;;
		2)
			clear
			local region=default
			if [[ $(curl -fsS --max-time 5 https://ipinfo.io/country) == CN ]]; then
				region=CN
			elif [[ -n $(curl -fsS --max-time 1 https://ipv6.ip.sb) ]]; then
				region=V6
			fi
			check_crontab_installed
			kejilion_update_cron "$region" || {
				echo "写入定时任务失败" >&2
				return 1
			}
			echo -e "${gl_lv}自动更新已开启，每天凌晨2点脚本会自动更新！${gl_bai}"
			send_stats "开启脚本自动更新"
			break_end
			;;
		3)
			clear
			kejilion_update_cron || { echo "关闭自动更新失败" >&2; return 1; }
			echo -e "${gl_lv}自动更新已关闭${gl_bai}"
			send_stats "关闭脚本自动更新"
			break_end
			;;
		*)
			kejilion_sh
			;;
	esac
done

}

kejilion_sh() {
while true; do
	if (( $# )); then
		choice=$1
		shift
	else
		kejilion_main_prompt || return 0
	fi
case $choice in
  1) linux_info ;;
  2) clear ; send_stats "系统更新" ; linux_update ;;
  3) clear ; send_stats "系统清理" ; linux_clean ;;
  4) linux_tools ;;
  5) linux_bbr ;;
  6) linux_docker ;;
  7) clear ; send_stats "warp管理" ; install wget
	wget -N https://gitlab.com/fscarmen/warp/-/raw/main/menu.sh ; bash menu.sh [option] [lisence/url/token]
	;;
  8) linux_test ;;
  9) linux_Oracle ;;
  10) linux_ldnmp ;;
  11) linux_panel ;;
  12) linux_work ;;
  13) linux_Settings ;;
  14) linux_cluster ;;
  15) kejilion_Affiliates ;;
  16) games_server_tools ;;
  17) kpanel_menu && continue ;;
  00) kejilion_update ;;
  *) echo "无效的输入!" ;;
esac
	break_end
done
}

# Versioned shared backup adapter. No downloaded helper or caller-supplied path.
kpanel_backup_center_dispatch() {
    local binary="/usr/local/libexec/kejilion-agent" metadata owner mode protocol
    [ "$(id -u)" = "0" ] || { echo "备份适配器需要 root" >&2; return 1; }
    [ -f "$binary" ] && [ -x "$binary" ] && [ ! -L "$binary" ] || { echo "缺少 KPanel 备份适配器，请安装匹配版本的 Agent" >&2; return 1; }
    metadata=$(stat -c '%u %a' "$binary") || return 1
    read -r owner mode <<< "$metadata"
    [[ "$owner" = "0" && "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
    (( (8#$mode & 0022) == 0 )) || { echo "备份适配器权限无效" >&2; return 1; }
    protocol=$("$binary" backup-center protocol) || return 1
    [ "$protocol" = '{"protocol":1,"format":1}' ] || { echo "备份适配器协议不兼容" >&2; return 1; }
    "$binary" backup-center "$@"
}

if [ "$#" -eq 0 ]; then
	if [[ ${BASH_SOURCE[0]:-} == "$0" ]]; then
		kejilion_sh "$kejilion_first_choice"
	else
		kejilion_sh
	fi
else
	# 如果有参数，执行相应函数
	case $1 in
		backup-center)
			shift
			kpanel_backup_center_dispatch "$@"
			;;
		install|add|安装)
			shift
			send_stats "安装软件"
			install "$@"
			;;
		remove|del|uninstall|卸载)
			shift
			send_stats "卸载软件"
			remove "$@"
			;;
		update|更新)
			linux_update
			;;
		clean|清理)
			linux_clean
			;;
		dd|重装)
			dd_xitong
			;;
		bbr3|bbrv3)
			if [ "${KJ_BBRV3_NONINTERACTIVE:-}" = "1" ]; then
				shift
				bbrv3 "$@"
			else
				bbrv3
			fi
			;;
		nhyh|内核优化)
			Kernel_optimize
			;;
		trash|hsz|回收站)
			linux_trash
			;;
		backup|bf|备份)
			linux_backup
			;;
		ssh|远程连接)
			ssh_manager
			;;

		rsync|远程同步)
			rsync_manager
			;;

		rsync_run)
			shift
			send_stats "定时rsync同步"
			run_task "$@"
			;;

		disk|硬盘管理)
			disk_manager
			;;

		http-site)
			shift
			kpanel_run_http_site "$@"
			;;
		wp|wordpress)
			shift
			ldnmp_wp "$@"

			;;
		discuz)
			shift
			kpanel_run_web_recipe_cli 3 "$@"
			;;
		kodbox)
			shift
			kpanel_run_web_recipe_cli 4 "$@"
			;;
		maccms)
			shift
			kpanel_run_web_recipe_cli 5 "$@"
			;;
		fastadmin)
			shift
			kpanel_run_web_recipe_cli 10 "$@"
			;;
		dujiaoka)
			shift
			kpanel_run_web_recipe_cli 6 "$@"
			;;
		flarum)
			shift
			kpanel_run_web_recipe_cli 7 "$@"
			;;
		typecho)
			shift
			kpanel_run_web_recipe_cli 8 "$@"
			;;
		linkstack)
			shift
			kpanel_run_web_recipe_cli 9 "$@"
			;;
		ai-prompt)
			shift
			kpanel_run_web_recipe_cli 27 "$@"
			;;
		php-site)
			shift
			kpanel_run_web_recipe_cli 20 "$@"
			;;
		redirect-site)
			shift
			kpanel_run_web_recipe_cli 22 "$@"
			;;
		domain-proxy)
			shift
			kpanel_run_web_recipe_cli 24 "$@"
			;;
		bitwarden-site)
			shift
			kpanel_run_web_recipe_cli 25 "$@"
			;;
		halo-site)
			shift
			kpanel_run_web_recipe_cli 26 "$@"
			;;
		loadbalance-site)
			shift
			kpanel_run_web_recipe_cli 28 "$@"
			;;
		static-site)
			shift
			kpanel_run_web_recipe_cli 30 "$@"
			;;
		fd|rp|反代)
			shift
			kpanel_proxy_cli "$@" || exit $?
			;;

		loadbalance|负载均衡)
			ldnmp_Proxy_backend
			;;


		stream|L4负载均衡)
			ldnmp_Proxy_backend_stream
			;;

		swap)
			shift
			send_stats "快速设置虚拟内存"
			add_swap "$@"
			;;

		time|时区)
			shift
			send_stats "快速设置时区"
			set_timedate "$@"
			;;

		dns)
			shift
			kpanel_set_dns_noninteractive "$@"
			;;

		ssh-port)
			shift
			kpanel_ssh_port_noninteractive "$@"
			;;

		test|check|体检|测试)
			shift
			if [ "${KJ_TEST_NONINTERACTIVE:-}" = "1" ]; then
				kpanel_run_test_noninteractive "$@"
			else
				linux_test
			fi
			;;


		iptables_open)
			iptables_open
			;;

		frps)
			frps_panel
			;;

		frpc)
			frpc_panel
			;;


		打开端口|dkdk)
			shift
			open_port "$@"
			;;

		关闭端口|gbdk)
			shift
			close_port "$@"
			;;

		放行IP|fxip)
			shift
			allow_ip "$@"
			;;

		阻止IP|zzip)
			shift
			block_ip "$@"
			;;

		防火墙|fhq)
			iptables_panel
			;;

		命令收藏夹|fav)
			linux_fav
			;;

		status|状态)
			shift
			send_stats "软件状态查看"
			status "$@"
			;;
		start|启动)
			shift
			send_stats "软件启动"
			start "$@"
			;;
		stop|停止)
			shift
			send_stats "软件暂停"
			stop "$@"
			;;
		restart|重启)
			shift
			send_stats "软件重启"
			restart "$@"
			;;

		enable|autostart|开机启动)
			shift
			send_stats "软件开机自启"
			enable "$@"
			;;

		ssl)
			shift
			if [ "${KJ_WEB_FORCE_RENEW:-0}" = "1" ]; then
				add_ssl "${1:-}"
				exit $?
			fi
			if [ "$1" = "ps" ]; then
				send_stats "查看证书状态"
				ssl_ps
			elif [ -z "$1" ]; then
				add_ssl
				send_stats "快速申请证书"
			elif [ -n "$1" ]; then
				add_ssl "$1"
				send_stats "快速申请证书"
			else
				k_info
			fi
			;;

		docker)
			shift
			case $1 in
				install|安装)
					send_stats "快捷安装docker"
					install_docker
					;;
				ps|容器)
					send_stats "快捷容器管理"
					docker_ps
					;;
				img|镜像)
					send_stats "快捷镜像管理"
					docker_image
					;;
				*)
					linux_docker
					;;
			esac
			;;

		web)
		   shift
			if [ "$1" = "env" ] || [ "$1" = "environment" ] || [ "$1" = "环境" ]; then
				shift
				kpanel_ldnmp_dispatch "$@"
			elif [ "$1" = "certificate-replace" ]; then
				shift
				kpanel_web_replace_certificate "$@"
				exit $?
			elif [ "$1" = "access-password" ]; then
				shift
				kpanel_web_access_password "$@"
				exit $?
			elif [ "$1" = "waf" ]; then
				shift
				shared_waf "$@"
			elif [ "$1" = "cache" ]; then
				web_cache
			elif [ "$1" = "del" ] || [ "$1" = "delete" ] || [ "$1" = "删除" ]; then
				shift
				web_del "$@"
			elif [ "$1" = "sec" ]; then
				web_security
			elif [ "$1" = "opt" ]; then
				web_optimization
			elif [ -z "$1" ]; then
				ldnmp_web_status
			else
				k_info
			fi
			;;

		kpanel)
			shift
			if [ "${1:-}" = "node" ]; then
				shift
				kpanel_node_dispatch "$@"
			elif [ "${1:-}" = "system-resource" ]; then
				shift
				kpanel_system_resource_dispatch "$@"
			elif [ "${1:-}" = "disk-management" ]; then
				shift
				kpanel_disk_management_dispatch "$@"
			elif [ "${1:-}" = "network-operations" ]; then
				shift
				kpanel_network_operations_dispatch "$@"
			elif [ "${1:-}" = "account-management" ]; then
				shift
				kpanel_account_dispatch "$@"
			elif [ "${1:-}" = "system-tuning" ]; then
				shift
				kpanel_system_tuning_dispatch "$@"
			elif [ "${1:-}" = "virus-scan" ]; then
				shift
				kpanel_virus_scan_dispatch "$@"
			else
				echo "用法: k kpanel node ... | system-resource ... | disk-management ... | network-operations ... | account-management ... | system-tuning ... | virus-scan ..." >&2
				return 2 2>/dev/null || exit 2
			fi
			;;


		app)
			shift
			send_stats "应用$@"
			linux_panel "$@"
			;;

		claw|oc|OpenClaw)
			moltbot_menu
			;;

		info)
			linux_info
			;;

		fail2ban|f2b)
			shift
			if [ "$#" -eq 0 ]; then
				fail2ban_panel
			else
				kpanel_f2b_dispatch "$@"
			fi
			;;


		sshkey)

			shift
			case "$1" in
				"" )
					# sshkey → 交互菜单
					send_stats "SSHKey 交互菜单"
					sshkey_panel
					;;
				github )
					shift
					send_stats "从 GitHub 导入 SSH 公钥"
					fetch_github_ssh_keys "$1"
					;;
				http://*|https://* )
					send_stats "从 URL 导入 SSH 公钥"
					fetch_remote_ssh_keys "$1"
					;;
				ssh-rsa*|ssh-ed25519*|ssh-ecdsa* )
					send_stats "公钥直接导入"
					import_sshkey "$1"
					;;
				* )
					echo "错误：未知参数 '$1'"
					echo "用法："
					echo "  k sshkey                  进入交互菜单"
					echo "  k sshkey \"<pubkey>\"     直接导入 SSH 公钥"
					echo "  k sshkey <url>            从 URL 导入 SSH 公钥"
					echo "  k sshkey github <user>    从 GitHub 导入 SSH 公钥"
					;;
			esac

			;;
		*)
			k_info
			;;
	esac
fi
