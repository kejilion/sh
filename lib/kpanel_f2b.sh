#!/bin/bash
# kejilion.sh module: kpanel_f2b
kj_require kpanel_common core || return 1

f2b_status() {
	 fail2ban-client reload
	 sleep 3
	 fail2ban-client status
}

f2b_status_xxx() {
	fail2ban-client status $xxx
}

check_f2b_status() {
	if command -v fail2ban-client >/dev/null 2>&1; then
		check_f2b_status="${gl_lv}已安装${gl_bai}"
	else
		check_f2b_status="${gl_hui}未安装${gl_bai}"
	fi
}

f2b_install_sshd() {

	if command -v apt &>/dev/null; then
		install rsyslog || return 1
		/bin/systemctl enable --now rsyslog.service || return 1
		if [ ! -e /var/log/auth.log ]; then
			touch /var/log/auth.log || return 1
			chmod 0640 /var/log/auth.log || return 1
		fi
	fi

	docker rm -f fail2ban >/dev/null 2>&1
	install fail2ban || return 1

	if command -v dnf &>/dev/null || command -v yum &>/dev/null; then
		install rsyslog || return 1
		/bin/systemctl enable --now rsyslog.service || return 1
		cd /etc/fail2ban/jail.d/
		curl --fail --silent --show-error --location \
			--output centos-ssh.conf \
			"${gh_proxy}raw.githubusercontent.com/kejilion/config/main/fail2ban/centos-ssh.conf" || return 1
		if [ ! -e /var/log/secure ]; then
			touch /var/log/secure || return 1
			chmod 0600 /var/log/secure || return 1
			command -v restorecon >/dev/null 2>&1 && restorecon /var/log/secure || true
		fi
	fi

	if command -v apk >/dev/null 2>&1; then
		rc-update add fail2ban default || return 1
		rc-service fail2ban start || return 1
	else
		/bin/systemctl enable --now fail2ban.service || return 1
	fi
	fail2ban-client -t >/dev/null 2>&1 || return 1
	if ! fail2ban-client reload >/dev/null 2>&1; then
		if command -v apk >/dev/null 2>&1; then
			rc-service fail2ban restart || return 1
		else
			/bin/systemctl restart fail2ban.service || return 1
		fi
	fi

}

kpanel_f2b_jail_name() {
	if grep -qi 'Alpine' /etc/issue 2>/dev/null &&
		{ [ -f /etc/fail2ban/filter.d/alpine-sshd.conf ] ||
		  [ -f /etc/fail2ban/jail.d/alpine-ssh.conf ] ||
		  [ -f /etc/fail2ban/jail.d/alpine-sshd.local ]; }; then
		printf '%s\n' "alpine-sshd"
	else
		printf '%s\n' "sshd"
	fi
}

kpanel_f2b_enabled() {
	local jail_name
	command -v fail2ban-client >/dev/null 2>&1 || return 1
	fail2ban-client ping >/dev/null 2>&1 || return 1
	jail_name=$(kpanel_f2b_jail_name)
	fail2ban-client status "$jail_name" >/dev/null 2>&1
}

kpanel_f2b_autostart() {
	if command -v apk >/dev/null 2>&1; then
		rc-update show default 2>/dev/null | grep -Eq '(^|[[:space:]])fail2ban([[:space:]]|$)'
	else
		/bin/systemctl is-enabled fail2ban.service >/dev/null 2>&1
	fi
}

kpanel_f2b_status() {
	local installed=false running=false enabled=false autostart=false
	local jail_name banned=0 jail_status=""
	jail_name=$(kpanel_f2b_jail_name)
	if command -v fail2ban-client >/dev/null 2>&1; then
		installed=true
		if fail2ban-client ping >/dev/null 2>&1; then
			running=true
			if jail_status=$(fail2ban-client status "$jail_name" 2>/dev/null); then
				enabled=true
				banned=$(printf '%s\n' "$jail_status" |
					awk -F: '/Currently banned/{gsub(/[[:space:]]/, "", $2); print $2; exit}')
				case "$banned" in
					''|*[!0-9]*) banned=0 ;;
				esac
			fi
		fi
		kpanel_f2b_autostart && autostart=true
	fi
	printf 'KPANEL_F2B_STATUS {"installed":%s,"running":%s,"enabled":%s,"autostart":%s,"jail":"%s","banned":%s}\n' \
		"$installed" "$running" "$enabled" "$autostart" "$jail_name" "$banned"
}

kpanel_f2b_dispatch() {
	local command="${1:-status}" changed=false
	printf '%s\n' "KPANEL_F2B_PROTOCOL 1"
	if [ "$command" = "manager" ]; then
		shift
		kpanel_f2b_manager_dispatch "$@"
		return $?
	fi
	case "$command" in
		status)
			kpanel_f2b_status
			;;
		enable)
			root_use
			if kpanel_f2b_enabled && kpanel_f2b_autostart; then
				printf '%s\n' "KPANEL_F2B_RESULT unchanged"
				kpanel_f2b_status
				return 0
			fi
			f2b_install_sshd || return 1
			kpanel_f2b_enabled || {
				echo "Fail2Ban SSH jail 未能正常启动" >&2
				return 1
			}
			changed=true
			printf 'KPANEL_F2B_RESULT %s\n' "$changed"
			kpanel_f2b_status
			;;
		disable)
			root_use
			if ! command -v fail2ban-client >/dev/null 2>&1; then
				printf '%s\n' "KPANEL_F2B_RESULT unchanged"
				kpanel_f2b_status
				return 0
			fi
			if command -v apk >/dev/null 2>&1; then
				service fail2ban stop >/dev/null 2>&1 || true
				rc-update del fail2ban default >/dev/null 2>&1 || true
			else
				/bin/systemctl disable --now fail2ban.service >/dev/null 2>&1 || return 1
			fi
			if fail2ban-client ping >/dev/null 2>&1; then
				echo "Fail2Ban 服务仍在运行" >&2
				return 1
			fi
			changed=true
			printf 'KPANEL_F2B_RESULT %s\n' "$changed"
			kpanel_f2b_status
			;;
		*)
			echo "用法: k f2b [status|enable|disable]" >&2
			return 2
			;;
	esac
}

kpanel_f2b_manager_config_file() {
	printf '%s/etc/fail2ban/jail.d/99-kejilion-sshd.local\n' "${KPANEL_F2B_TEST_ROOT:-}"
}

kpanel_f2b_manager_log_file() {
	printf '%s/var/log/fail2ban.log\n' "${KPANEL_F2B_TEST_ROOT:-}"
}

kpanel_f2b_manager_emit() {
	local status="$1" version="${2:-}" backup="${3:-}"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || version="$(kpanel_system_resource_zero_version)"
	printf 'KPANEL_F2B_MANAGER_STATUS=%s\n' "$status"
	printf 'KPANEL_F2B_MANAGER_VERSION=%s\n' "$version"
	[ -z "$backup" ] || printf 'KPANEL_F2B_MANAGER_BACKUP=%s\n' "$backup"
}

kpanel_f2b_manager_error() {
	printf '错误: %s\n' "$1" >&2
}

kpanel_f2b_manager_valid_address() {
	local value="$1"
	[ -n "$value" ] && [ "${#value}" -le 80 ] &&
		[[ "$value" != *$'\n'* ]] && [[ "$value" != *$'\r'* ]] &&
		command -v python3 >/dev/null 2>&1 &&
		python3 -c 'import ipaddress,sys; value=sys.argv[1]; ipaddress.ip_network(value, strict=False) if "/" in value else ipaddress.ip_address(value)' "$value" >/dev/null 2>&1
}

kpanel_f2b_manager_valid_ip() {
	local value="$1"
	[ -n "$value" ] && [ "${#value}" -le 80 ] && [[ "$value" != */* ]] &&
		command -v python3 >/dev/null 2>&1 &&
		python3 -c 'import ipaddress,sys; ipaddress.ip_address(sys.argv[1])' "$value" >/dev/null 2>&1
}

kpanel_f2b_manager_profile_values() {
	case "$1" in
		mild) printf '%s\n' "600 600 8" ;;
		standard) printf '%s\n' "3600 600 5" ;;
		strict) printf '%s\n' "43200 600 3" ;;
		*) return 1 ;;
	esac
}

kpanel_f2b_manager_profile() {
	case "$1:$2:$3" in
		600:600:8) printf '%s\n' "mild" ;;
		3600:600:5) printf '%s\n' "standard" ;;
		43200:600:3) printf '%s\n' "strict" ;;
		*) printf '%s\n' "custom" ;;
	esac
}

kpanel_f2b_manager_read_number() {
	local jail="$1" key="$2" fallback="$3" value
	value="$(fail2ban-client get "$jail" "$key" 2>/dev/null | tail -n 1 | tr -d '[:space:]')" || true
	[[ "$value" =~ ^[0-9]+$ ]] && [ "$value" -le 315360000 ] || value="$fallback"
	printf '%s\n' "$value"
}

kpanel_f2b_manager_collect() {
	local status_file token raw line hex log_file
	F2B_MANAGER_INSTALLED=false
	F2B_MANAGER_RUNNING=false
	F2B_MANAGER_ENABLED=false
	F2B_MANAGER_AUTOSTART=false
	F2B_MANAGER_JAIL="$(kpanel_f2b_jail_name)"
	F2B_MANAGER_CURRENT_FAILED=0
	F2B_MANAGER_TOTAL_FAILED=0
	F2B_MANAGER_CURRENT_BANNED=0
	F2B_MANAGER_TOTAL_BANNED=0
	F2B_MANAGER_BANTIME=3600
	F2B_MANAGER_FINDTIME=600
	F2B_MANAGER_MAXRETRY=5
	F2B_MANAGER_PROFILE=standard
	F2B_MANAGER_BANS=()
	F2B_MANAGER_TRUSTED=()
	F2B_MANAGER_EVENTS=()
	F2B_MANAGER_BANS_TRUNCATED=false

	command -v fail2ban-client >/dev/null 2>&1 || return 0
	F2B_MANAGER_INSTALLED=true
	fail2ban-client ping >/dev/null 2>&1 || {
		kpanel_f2b_autostart && F2B_MANAGER_AUTOSTART=true
		return 0
	}
	F2B_MANAGER_RUNNING=true
	kpanel_f2b_autostart && F2B_MANAGER_AUTOSTART=true
	status_file="$(mktemp /tmp/kejilion-f2b-status.XXXXXX)" || return 1
	if ! fail2ban-client status "$F2B_MANAGER_JAIL" > "$status_file" 2>/dev/null; then
		rm -f -- "$status_file"
		return 0
	fi
	if ! kpanel_system_resource_file_within_bounds "$status_file" 4194304 4096; then
		rm -f -- "$status_file"
		return 1
	fi
	F2B_MANAGER_ENABLED=true
	F2B_MANAGER_CURRENT_FAILED="$(awk -F: '/Currently failed/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "$status_file")"
	F2B_MANAGER_TOTAL_FAILED="$(awk -F: '/Total failed/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "$status_file")"
	F2B_MANAGER_CURRENT_BANNED="$(awk -F: '/Currently banned/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "$status_file")"
	F2B_MANAGER_TOTAL_BANNED="$(awk -F: '/Total banned/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "$status_file")"
	for token in F2B_MANAGER_CURRENT_FAILED F2B_MANAGER_TOTAL_FAILED F2B_MANAGER_CURRENT_BANNED F2B_MANAGER_TOTAL_BANNED; do
		raw="${!token}"
		[[ "$raw" =~ ^[0-9]+$ ]] && [ "$raw" -le 1000000000 ] || printf -v "$token" '%s' 0
	done
	raw="$(awk -F: '/Banned IP list/{sub(/^[^:]*:[[:space:]]*/, ""); print; exit}' "$status_file")"
	rm -f -- "$status_file"
	for token in $raw; do
		if kpanel_f2b_manager_valid_ip "$token"; then
			if [ "${#F2B_MANAGER_BANS[@]}" -lt 256 ]; then
				F2B_MANAGER_BANS+=("$token")
			else
				F2B_MANAGER_BANS_TRUNCATED=true
				break
			fi
		fi
	done

	F2B_MANAGER_BANTIME="$(kpanel_f2b_manager_read_number "$F2B_MANAGER_JAIL" bantime 3600)"
	F2B_MANAGER_FINDTIME="$(kpanel_f2b_manager_read_number "$F2B_MANAGER_JAIL" findtime 600)"
	F2B_MANAGER_MAXRETRY="$(kpanel_f2b_manager_read_number "$F2B_MANAGER_JAIL" maxretry 5)"
	[ "$F2B_MANAGER_MAXRETRY" -ge 1 ] && [ "$F2B_MANAGER_MAXRETRY" -le 1000 ] || F2B_MANAGER_MAXRETRY=5
	F2B_MANAGER_PROFILE="$(kpanel_f2b_manager_profile "$F2B_MANAGER_BANTIME" "$F2B_MANAGER_FINDTIME" "$F2B_MANAGER_MAXRETRY")"

	raw="$(fail2ban-client get "$F2B_MANAGER_JAIL" ignoreip 2>/dev/null || true)"
	for token in $raw; do
		token="${token#[}"
		token="${token%]}"
		token="${token%,}"
		token="${token#\'}"
		token="${token%\'}"
		if kpanel_f2b_manager_valid_address "$token"; then
			[ "${#F2B_MANAGER_TRUSTED[@]}" -ge 64 ] || F2B_MANAGER_TRUSTED+=("$token")
		fi
	done

	log_file="$(kpanel_f2b_manager_log_file)"
	if [ -f "$log_file" ] && [ ! -L "$log_file" ]; then
		while IFS= read -r line; do
			[ "${#line}" -le 2048 ] || line="${line:0:2048}"
			hex="$(printf '%s' "$line" | od -An -v -tx1 | tr -d ' \n')" || continue
			[ -n "$hex" ] && F2B_MANAGER_EVENTS+=("$hex")
		done < <(tail -n 200 -- "$log_file" 2>/dev/null | grep -E '\[(sshd|alpine-sshd)\].*(Found|Ban|Unban)[[:space:]]' | tail -n 20)
	fi
}

kpanel_f2b_manager_set_version() {
	local canonical config_file config_hash=absent value version
	kpanel_f2b_manager_collect || return 1
	canonical="$(mktemp /tmp/kejilion-f2b-version.XXXXXX)" || return 1
	config_file="$(kpanel_f2b_manager_config_file)"
	if [ -f "$config_file" ] && [ ! -L "$config_file" ]; then
		config_hash="$(sha256sum -- "$config_file" 2>/dev/null | awk '{print $1}')"
	fi
	{
		printf 'installed=%s\nrunning=%s\nenabled=%s\nautostart=%s\njail=%s\n' \
			"$F2B_MANAGER_INSTALLED" "$F2B_MANAGER_RUNNING" "$F2B_MANAGER_ENABLED" "$F2B_MANAGER_AUTOSTART" "$F2B_MANAGER_JAIL"
		printf 'bantime=%s\nfindtime=%s\nmaxretry=%s\nconfig=%s\n' \
			"$F2B_MANAGER_BANTIME" "$F2B_MANAGER_FINDTIME" "$F2B_MANAGER_MAXRETRY" "$config_hash"
		printf '%s\n' "${F2B_MANAGER_TRUSTED[@]}" | sed '/^$/d' | sort -u | sed 's/^/trusted=/'
	} > "$canonical"
	version="$(sha256sum -- "$canonical" 2>/dev/null | awk '{print $1}')"
	rm -f -- "$canonical"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || return 1
	F2B_MANAGER_VERSION="$version"
}

kpanel_f2b_manager_current_version() {
	kpanel_f2b_manager_set_version || return 1
	printf '%s\n' "$F2B_MANAGER_VERSION"
}

kpanel_f2b_manager_snapshot() {
	local status="${1:-ok}" backup="${2:-}" version value
	kpanel_f2b_manager_set_version || {
		kpanel_f2b_manager_emit failed ""
		return 1
	}
	version="$F2B_MANAGER_VERSION"
	kpanel_f2b_manager_emit "$status" "$version" "$backup"
	printf 'KPANEL_F2B_MANAGER_INSTALLED=%s\n' "$F2B_MANAGER_INSTALLED"
	printf 'KPANEL_F2B_MANAGER_RUNNING=%s\n' "$F2B_MANAGER_RUNNING"
	printf 'KPANEL_F2B_MANAGER_ENABLED=%s\n' "$F2B_MANAGER_ENABLED"
	printf 'KPANEL_F2B_MANAGER_AUTOSTART=%s\n' "$F2B_MANAGER_AUTOSTART"
	printf 'KPANEL_F2B_MANAGER_JAIL=%s\n' "$F2B_MANAGER_JAIL"
	printf 'KPANEL_F2B_MANAGER_CURRENT_FAILED=%s\n' "$F2B_MANAGER_CURRENT_FAILED"
	printf 'KPANEL_F2B_MANAGER_TOTAL_FAILED=%s\n' "$F2B_MANAGER_TOTAL_FAILED"
	printf 'KPANEL_F2B_MANAGER_CURRENT_BANNED=%s\n' "$F2B_MANAGER_CURRENT_BANNED"
	printf 'KPANEL_F2B_MANAGER_TOTAL_BANNED=%s\n' "$F2B_MANAGER_TOTAL_BANNED"
	printf 'KPANEL_F2B_MANAGER_BANTIME=%s\n' "$F2B_MANAGER_BANTIME"
	printf 'KPANEL_F2B_MANAGER_FINDTIME=%s\n' "$F2B_MANAGER_FINDTIME"
	printf 'KPANEL_F2B_MANAGER_MAXRETRY=%s\n' "$F2B_MANAGER_MAXRETRY"
	printf 'KPANEL_F2B_MANAGER_PROFILE=%s\n' "$F2B_MANAGER_PROFILE"
	printf 'KPANEL_F2B_MANAGER_BANS_TRUNCATED=%s\n' "$F2B_MANAGER_BANS_TRUNCATED"
	for value in "${F2B_MANAGER_BANS[@]}"; do printf 'KPANEL_F2B_MANAGER_BAN=%s\n' "$value"; done
	for value in "${F2B_MANAGER_TRUSTED[@]}"; do printf 'KPANEL_F2B_MANAGER_TRUSTED=%s\n' "$value"; done
	for value in "${F2B_MANAGER_EVENTS[@]}"; do printf 'KPANEL_F2B_MANAGER_EVENT_HEX=%s\n' "$value"; done
}

kpanel_f2b_manager_set_file_identity() {
	local path="$1"
	if [ -n "${KPANEL_F2B_TEST_ROOT:-}" ]; then
		chmod 600 -- "$path"
	else
		chown 0:0 -- "$path" && chmod 600 -- "$path"
	fi
}

kpanel_f2b_manager_write_config() {
	local jail="$1" bantime="$2" findtime="$3" maxretry="$4" config_file config_dir temporary value
	shift 4
	config_file="$(kpanel_f2b_manager_config_file)"
	config_dir="$(dirname -- "$config_file")"
	[ -d "$config_dir" ] && [ ! -L "$config_dir" ] && [ ! -L "$config_file" ] || return 1
	temporary="$(mktemp "$config_dir/.99-kejilion-sshd.local.XXXXXX")" || return 1
	{
		printf '[%s]\n' "$jail"
		printf '%s\n' '# Managed by kejilion.sh for SSH defense'
		printf 'enabled = true\nbantime = %s\nfindtime = %s\nmaxretry = %s\n' "$bantime" "$findtime" "$maxretry"
		if [ "$#" -gt 0 ]; then
			printf 'ignoreip ='
			for value in "$@"; do printf ' %s' "$value"; done
			printf '\n'
		fi
	} > "$temporary" || { rm -f -- "$temporary"; return 1; }
	kpanel_f2b_manager_set_file_identity "$temporary" && mv -f -- "$temporary" "$config_file"
}

kpanel_f2b_manager_restore_config() {
	local snapshot="$1" config_file
	config_file="$(kpanel_f2b_manager_config_file)"
	if [ "$(cat "$snapshot/config.existed" 2>/dev/null)" = true ]; then
		cp -a -- "$snapshot/config" "$config_file" || return 1
	else
		rm -f -- "$config_file" || return 1
	fi
	fail2ban-client -t >/dev/null 2>&1 && fail2ban-client reload >/dev/null 2>&1
}

kpanel_f2b_manager_config_failure() {
	local snapshot="$1" message="$2" version recovery=""
	kpanel_f2b_manager_error "$message"
	if kpanel_f2b_manager_restore_config "$snapshot"; then
		version="$(kpanel_f2b_manager_current_version 2>/dev/null || true)"
		rm -rf -- "$snapshot"
		kpanel_f2b_manager_emit failed "$version"
	else
		recovery="$(kpanel_system_resource_persist_recovery_snapshot "$snapshot" ssh-defense 2>/dev/null || true)"
		version="$(kpanel_f2b_manager_current_version 2>/dev/null || true)"
		kpanel_f2b_manager_emit rollback-failed "$version" "$recovery"
	fi
	return 1
}

kpanel_f2b_manager_config_action() {
	local action="$1" expected="$2" value="$3" current_version profile bantime findtime maxretry snapshot config_file
	local trusted=() item changed=false
	kpanel_f2b_manager_set_version || { kpanel_f2b_manager_emit failed ""; return 1; }
	current_version="$F2B_MANAGER_VERSION"
	if [ "$current_version" != "$expected" ]; then
		kpanel_f2b_manager_emit conflict "$current_version"
		return 2
	fi
	[ "$F2B_MANAGER_ENABLED" = true ] || { kpanel_f2b_manager_error "SSH jail 未运行"; kpanel_f2b_manager_emit failed "$current_version"; return 1; }
	bantime="$F2B_MANAGER_BANTIME"; findtime="$F2B_MANAGER_FINDTIME"; maxretry="$F2B_MANAGER_MAXRETRY"
	trusted=("${F2B_MANAGER_TRUSTED[@]}")
	case "$action" in
		set-profile)
			read -r bantime findtime maxretry <<< "$(kpanel_f2b_manager_profile_values "$value")" || return 2
			[ "$F2B_MANAGER_PROFILE" = "$value" ] || changed=true
			;;
		add-trusted)
			kpanel_f2b_manager_valid_address "$value" || return 2
			for item in "${trusted[@]}"; do [ "$item" != "$value" ] || { kpanel_f2b_manager_snapshot unchanged; return 0; }; done
			[ "${#trusted[@]}" -lt 64 ] || { kpanel_f2b_manager_error "信任地址已达到 64 条上限"; return 1; }
			trusted+=("$value"); changed=true
			;;
		remove-trusted)
			kpanel_f2b_manager_valid_address "$value" || return 2
			local filtered=()
			for item in "${trusted[@]}"; do [ "$item" = "$value" ] || filtered+=("$item"); done
			[ "${#filtered[@]}" -ne "${#trusted[@]}" ] || { kpanel_f2b_manager_snapshot unchanged; return 0; }
			trusted=("${filtered[@]}"); changed=true
			;;
		*) return 2 ;;
	esac
	[ "$changed" = true ] || { kpanel_f2b_manager_snapshot unchanged; return 0; }
	snapshot="$(kpanel_system_resource_tempdir ssh-defense)" || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
	config_file="$(kpanel_f2b_manager_config_file)"
	if [ -f "$config_file" ] && [ ! -L "$config_file" ]; then
		printf '%s\n' true > "$snapshot/config.existed"
		cp -a -- "$config_file" "$snapshot/config" || { rm -rf -- "$snapshot"; return 1; }
	else
		printf '%s\n' false > "$snapshot/config.existed"
	fi
	kpanel_f2b_manager_write_config "$F2B_MANAGER_JAIL" "$bantime" "$findtime" "$maxretry" "${trusted[@]}" ||
		kpanel_f2b_manager_config_failure "$snapshot" "无法写入 SSH 防御配置" || return 1
	fail2ban-client -t >/dev/null 2>&1 || kpanel_f2b_manager_config_failure "$snapshot" "Fail2Ban 配置验证失败" || return 1
	fail2ban-client reload >/dev/null 2>&1 || kpanel_f2b_manager_config_failure "$snapshot" "Fail2Ban 配置重载失败" || return 1
	kpanel_f2b_manager_collect || kpanel_f2b_manager_config_failure "$snapshot" "SSH 防御配置回读失败" || return 1
	[ "$F2B_MANAGER_BANTIME" = "$bantime" ] && [ "$F2B_MANAGER_FINDTIME" = "$findtime" ] && [ "$F2B_MANAGER_MAXRETRY" = "$maxretry" ] ||
		kpanel_f2b_manager_config_failure "$snapshot" "SSH 防御策略回读不一致" || return 1
	case "$action" in
		add-trusted)
			for item in "${F2B_MANAGER_TRUSTED[@]}"; do [ "$item" != "$value" ] || changed=verified; done
			[ "$changed" = verified ] || kpanel_f2b_manager_config_failure "$snapshot" "SSH 防御信任地址回读不一致" || return 1
			;;
		remove-trusted)
			for item in "${F2B_MANAGER_TRUSTED[@]}"; do
				[ "$item" != "$value" ] || kpanel_f2b_manager_config_failure "$snapshot" "SSH 防御信任地址仍然生效" || return 1
			done
			;;
	esac
	rm -rf -- "$snapshot"
	kpanel_f2b_manager_snapshot applied
}

kpanel_f2b_manager_unban_action() {
	local expected="$1" address="${2:-}" current_version item target changed=false
	local targets=()
	kpanel_f2b_manager_set_version || { kpanel_f2b_manager_emit failed ""; return 1; }
	current_version="$F2B_MANAGER_VERSION"
	[ "$current_version" = "$expected" ] || { kpanel_f2b_manager_emit conflict "$current_version"; return 2; }
	[ "$F2B_MANAGER_ENABLED" = true ] || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
	if [ -n "$address" ]; then
		kpanel_f2b_manager_valid_ip "$address" || return 2
		for item in "${F2B_MANAGER_BANS[@]}"; do
			[ "$item" = "$address" ] || continue
			fail2ban-client set "$F2B_MANAGER_JAIL" unbanip --report-absent "$address" >/dev/null 2>&1 || {
				kpanel_f2b_manager_emit needs-attention "$current_version"
				return 1
			}
			targets+=("$address")
			changed=true
		done
	else
		for item in "${F2B_MANAGER_BANS[@]}"; do
			fail2ban-client set "$F2B_MANAGER_JAIL" unbanip --report-absent "$item" >/dev/null 2>&1 || {
				kpanel_f2b_manager_emit needs-attention "$current_version"
				return 1
			}
			targets+=("$item")
			changed=true
		done
	fi
	if [ "$changed" = true ]; then
		kpanel_f2b_manager_collect || { kpanel_f2b_manager_emit needs-attention "$current_version"; return 1; }
		for target in "${targets[@]}"; do
			for item in "${F2B_MANAGER_BANS[@]}"; do
				[ "$item" != "$target" ] || {
					kpanel_f2b_manager_error "SSH 封禁解除后回读不一致"
					kpanel_f2b_manager_emit needs-attention "$current_version"
					return 1
				}
			done
		done
	fi
	kpanel_f2b_manager_snapshot "$([ "$changed" = true ] && printf applied || printf unchanged)"
}

kpanel_f2b_manager_service_action() {
	local action="$1" current_version changed=false
	root_use
	current_version="$(kpanel_f2b_manager_current_version 2>/dev/null || true)"
	case "$action" in
		enable)
			if kpanel_f2b_enabled && kpanel_f2b_autostart; then kpanel_f2b_manager_snapshot unchanged; return 0; fi
			f2b_install_sshd >/dev/null || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			kpanel_f2b_enabled || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			changed=true
			;;
		disable)
			if ! command -v fail2ban-client >/dev/null 2>&1; then kpanel_f2b_manager_snapshot unchanged; return 0; fi
			if command -v apk >/dev/null 2>&1; then
				service fail2ban stop >/dev/null 2>&1 || true
				rc-update del fail2ban default >/dev/null 2>&1 || true
			else
				/bin/systemctl disable --now fail2ban.service >/dev/null 2>&1 || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			fi
			fail2ban-client ping >/dev/null 2>&1 && { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			changed=true
			;;
		uninstall)
			if ! command -v fail2ban-client >/dev/null 2>&1; then kpanel_f2b_manager_snapshot unchanged; return 0; fi
			remove fail2ban >/dev/null 2>&1 || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			rm -rf -- "${KPANEL_F2B_TEST_ROOT:-}/etc/fail2ban" || { kpanel_f2b_manager_emit failed "$current_version"; return 1; }
			changed=true
			;;
		*) return 2 ;;
	esac
	kpanel_f2b_manager_snapshot "$([ "$changed" = true ] && printf applied || printf unchanged)"
}

kpanel_f2b_manager_run_locked() (
	local action="$1"
	shift
	case "$action" in
		set-profile|add-trusted|remove-trusted) kpanel_f2b_manager_config_action "$action" "$@" ;;
		unban) kpanel_f2b_manager_unban_action "$@" ;;
		unban-all) kpanel_f2b_manager_unban_action "$1" ;;
		enable|disable|uninstall) kpanel_f2b_manager_service_action "$action" ;;
		*) return 2 ;;
	esac
)

kpanel_f2b_manager_dispatch() {
	local action="${1:-status}" expected value lock_file rc
	shift || true
	printf '%s\n' "KPANEL_F2B_MANAGER_PROTOCOL 1"
	case "$action" in
		status)
			[ "$#" -eq 0 ] || return 2
			kpanel_f2b_manager_snapshot ok
			;;
		set-profile)
			[ "$#" -eq 2 ] && kpanel_system_resource_valid_version "$1" && kpanel_f2b_manager_profile_values "$2" >/dev/null || return 2
			expected="$1"; value="$2"
			;;
		add-trusted|remove-trusted)
			[ "$#" -eq 2 ] && kpanel_system_resource_valid_version "$1" && kpanel_f2b_manager_valid_address "$2" || return 2
			expected="$1"; value="$2"
			;;
		unban)
			[ "$#" -eq 2 ] && kpanel_system_resource_valid_version "$1" && kpanel_f2b_manager_valid_ip "$2" || return 2
			expected="$1"; value="$2"
			;;
		unban-all)
			[ "$#" -eq 1 ] && kpanel_system_resource_valid_version "$1" || return 2
			expected="$1"
			;;
		enable|disable|uninstall)
			[ "$#" -eq 0 ] || return 2
			;;
		*)
			kpanel_f2b_manager_error "用法: k f2b manager <status|enable|disable|set-profile|unban|unban-all|add-trusted|remove-trusted|uninstall>"
			return 2
			;;
	esac
	[ "$action" = status ] && return 0
	lock_file="$(kpanel_system_resource_prepare_lock_file)" || { kpanel_f2b_manager_emit failed ""; return 1; }
	exec 9<>"$lock_file" || { kpanel_f2b_manager_emit failed ""; return 1; }
	if ! flock -w 5 9; then kpanel_f2b_manager_emit conflict "$(kpanel_f2b_manager_current_version 2>/dev/null || true)"; return 2; fi
	case "$action" in
		set-profile|add-trusted|remove-trusted|unban) kpanel_f2b_manager_run_locked "$action" "$expected" "$value" ;;
		unban-all) kpanel_f2b_manager_run_locked "$action" "$expected" ;;
		*) kpanel_f2b_manager_run_locked "$action" ;;
	esac
}

f2b_sshd() {
	if grep -q 'Alpine' /etc/issue; then
		xxx=alpine-sshd
		f2b_status_xxx
	else
		xxx=sshd
		f2b_status_xxx
	fi
}

f2b_basic_config() {
	root_use
	install nano

	if ! command -v fail2ban-client >/dev/null 2>&1; then
		echo -e "${gl_hui}未检测到 fail2ban-client，请先安装 fail2ban。${gl_bai}"
		return
	fi

	local jail_name="sshd"
	if grep -qi 'Alpine' /etc/issue 2>/dev/null; then
		# Alpine 默认 jail 通常为 sshd；仅当检测到自定义 alpine-sshd 规则时才切换
		if [ -f /etc/fail2ban/filter.d/alpine-sshd.conf ] || [ -f /etc/fail2ban/jail.d/alpine-ssh.conf ] || [ -f /etc/fail2ban/jail.d/alpine-sshd.local ]; then
			jail_name="alpine-sshd"
		fi
	fi

	echo "即将配置 SSH jail：$jail_name"
	read -e -p "封禁时长 bantime (秒/分钟/小时，如 3600 或 1h) [默认 1h]: " bantime
	read -e -p "时间窗口 findtime (秒/分钟/小时，如 600 或 10m) [默认 10m]: " findtime
	read -e -p "重试次数 maxretry (整数) [默认 5]: " maxretry

	bantime=${bantime:-1h}
	findtime=${findtime:-10m}
	maxretry=${maxretry:-5}

	mkdir -p /etc/fail2ban/jail.d
	cat > /etc/fail2ban/jail.d/sshd.local <<EOF
[$jail_name]
# Managed by kejilion.sh
# Note: enable the jail so these parameters take effect
enabled = true
bantime = $bantime
findtime = $findtime
maxretry = $maxretry
EOF

	# Ensure a logfile exists for sshd jail on Debian/Ubuntu minimal images
	# (without it, fail2ban-server may refuse to start)
	if [ "$jail_name" = "sshd" ]; then
		if [ -f /etc/fail2ban/jail.d/sshd.local ]; then
			grep -qE '^\s*logpath\s*=' /etc/fail2ban/jail.d/sshd.local || echo 'logpath = /var/log/auth.log' >> /etc/fail2ban/jail.d/sshd.local
		fi
	fi

	echo -e "${gl_lv}已写入配置${gl_bai}: /etc/fail2ban/jail.d/sshd.local"
	fail2ban-client reload >/dev/null 2>&1 || true
	sleep 2
	fail2ban-client status $jail_name || true
}

f2b_edit_config() {
	root_use
	install nano

	if [ ! -d /etc/fail2ban ]; then
		echo -e "${gl_hui}/etc/fail2ban 不存在，请先安装 fail2ban。${gl_bai}"
		return
	fi

	mkdir -p /etc/fail2ban/jail.d
	local cfg="/etc/fail2ban/jail.d/sshd.local"
	[ -f "$cfg" ] || printf "[sshd]\n# bantime/findtime/maxretry\n" > "$cfg"

	nano "$cfg"
	echo -e "${gl_lv}已保存${gl_bai}，正在 reload fail2ban..."
	fail2ban-client reload >/dev/null 2>&1 || true
}

fail2ban_panel() {
		  root_use
		  send_stats "ssh防御"
		  while true; do

				check_f2b_status
				echo -e "SSH防御程序 $check_f2b_status"
				echo "fail2ban是一个SSH防止暴力破解工具"
				echo "官网介绍: ${gh_proxy}github.com/fail2ban/fail2ban"
				echo "------------------------"
				echo "1. 安装防御程序"
				echo "------------------------"
				echo "2. 查看SSH拦截记录"
				echo "3. 日志实时监控"
				echo "------------------------"
				echo "4. 基础参数配置（封禁时长/时间窗口/重试次数）"
				echo "5. 编辑配置文件（nano）"
				echo "------------------------"
				echo "9. 卸载防御程序"
				echo "------------------------"
				echo "0. 返回上一级选单"
				echo "------------------------"
				read -e -p "请输入你的选择: " sub_choice
				case $sub_choice in
					1)
						f2b_install_sshd
						cd ~
						f2b_status
						break_end
						;;
					2)
						echo "------------------------"
						f2b_sshd
						echo "------------------------"
						break_end
						;;
					3)
						tail -f /var/log/fail2ban.log
						break
						;;
					4)
						send_stats "SSH防御基础参数配置"
						f2b_basic_config
						break_end
						;;
					5)
						send_stats "SSH防御编辑配置文件"
						f2b_edit_config
						break_end
						;;
					9)
						remove fail2ban
						rm -rf /etc/fail2ban
						echo "Fail2Ban防御程序已卸载"
						break
						;;
					*)
						break
						;;
				esac
		  done

}
