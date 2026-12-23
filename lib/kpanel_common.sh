#!/bin/bash
# kejilion.sh module: kpanel_common

kpanel_system_resource_zero_version() {
	printf '%064d' 0
}

kpanel_system_resource_emit() {
	local status="$1"
	local version="$2"
	local backup="${3:-}"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || version="$(kpanel_system_resource_zero_version)"
	printf 'KPANEL_SYSTEM_RESOURCE_STATUS=%s\n' "$status"
	printf 'KPANEL_SYSTEM_RESOURCE_VERSION=%s\n' "$version"
	[ -z "$backup" ] || printf 'KPANEL_SYSTEM_RESOURCE_BACKUP=%s\n' "$backup"
}

kpanel_system_resource_error() {
	printf '错误: %s\n' "$1" >&2
}

kpanel_system_resource_valid_version() {
	[[ "$1" =~ ^[0-9a-f]{64}$ ]]
}

kpanel_system_resource_single_line() {
	local value="$1"
	local maximum="$2"
	local bytes
	bytes="$(printf '%s' "$value" | wc -c)" || return 1
	[ "$bytes" -le "$maximum" ] &&
		[[ "$value" != *$'\n'* ]] &&
		[[ "$value" != *$'\r'* ]]
}

kpanel_system_resource_copy_identity() {
	local source="$1"
	local target="$2"
	local mode owner
	mode="$(stat -c '%a' "$source" 2>/dev/null)" || return 1
	owner="$(stat -c '%u:%g' "$source" 2>/dev/null)" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [[ "$owner" =~ ^[0-9]+:[0-9]+$ ]] || return 1
	chown "$owner" "$target" >/dev/null 2>&1 &&
		chmod "$mode" "$target" >/dev/null 2>&1
}

kpanel_system_resource_file_within_bounds() {
	local path="$1"
	local maximum_bytes="$2"
	local maximum_lines="$3"
	local bytes lines
	bytes="$(wc -c < "$path" 2>/dev/null)" || return 1
	lines="$(awk 'END {print NR + 0}' "$path" 2>/dev/null)" || return 1
	[ "$bytes" -le "$maximum_bytes" ] && [ "$lines" -le "$maximum_lines" ]
}

kpanel_system_resource_hosts_file() {
	printf '%s\n' "/etc/hosts"
}

kpanel_system_resource_lock_dir() {
	printf '%s\n' "/run/kejilion-system-resource"
}

kpanel_system_resource_lock_owner_uid() {
	printf '0\n'
}

kpanel_system_resource_lock_stat_uid() {
	stat -c '%u' "$1" 2>/dev/null
}

kpanel_system_resource_lock_stat_mode() {
	stat -c '%a' "$1" 2>/dev/null
}

kpanel_system_resource_lock_file() {
	printf '%s/system-resource.lock\n' "$(kpanel_system_resource_lock_dir)"
}

kpanel_system_resource_interfaces_dir() {
	printf '%s\n' "/sys/class/net"
}

kpanel_system_resource_iptables_rules_file() {
	printf '%s\n' "/etc/iptables/rules.v4"
}

kpanel_system_resource_tempdir() {
	local resource="$1"
	local directory
	directory="$(mktemp -d "/tmp/kejilion-system-resource-${resource}.XXXXXX")" || return 1
	chmod 700 "$directory" || {
		rm -rf -- "$directory"
		return 1
	}
	printf '%s\n' "$directory"
}

kpanel_system_resource_state_root() {
	printf '%s\n' "/var/lib/kejilion-panel"
}

kpanel_system_resource_path_has_no_symlink() {
	local path="$1"
	local remainder current="" component
	local components=()

	[[ "$path" = /* ]] && [ "$path" != "/" ] || return 1
	remainder="${path#/}"
	IFS=/ read -r -a components <<< "$remainder"
	for component in "${components[@]}"; do
		[ -n "$component" ] && [ "$component" != "." ] && [ "$component" != ".." ] || return 1
		current="$current/$component"
		[ ! -L "$current" ] || return 1
	done
}

kpanel_system_resource_lock_path_secure() {
	local path="$1"
	local kind="$2"
	local required_mode="${3:-}"
	local uid expected_uid mode

	[ ! -L "$path" ] || return 1
	case "$kind" in
		directory) [ -d "$path" ] ;;
		file) [ -f "$path" ] ;;
		*) return 1 ;;
	esac || return 1
	uid="$(kpanel_system_resource_lock_stat_uid "$path")" || return 1
	expected_uid="$(kpanel_system_resource_lock_owner_uid)" || return 1
	[[ "$uid" =~ ^[0-9]+$ ]] && [[ "$expected_uid" =~ ^[0-9]+$ ]] &&
		[ "$uid" = "$expected_uid" ] || return 1
	mode="$(kpanel_system_resource_lock_stat_mode "$path")" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
	[ "$((8#$mode & 0022))" -eq 0 ] || return 1
	[ -z "$required_mode" ] || [ "$((8#$mode & 0777))" -eq "$((8#$required_mode))" ]
}

kpanel_system_resource_prepare_lock_file() {
	local lock_dir lock_parent lock_file

	lock_dir="$(kpanel_system_resource_lock_dir)" || return 1
	lock_file="$(kpanel_system_resource_lock_file)" || return 1
	kpanel_system_resource_single_line "$lock_dir" 1024 || return 1
	kpanel_system_resource_single_line "$lock_file" 1024 || return 1
	[[ "$lock_dir" = /* ]] && [ "$lock_file" = "$lock_dir/system-resource.lock" ] || return 1
	kpanel_system_resource_path_has_no_symlink "$lock_dir" || return 1
	lock_parent="$(dirname -- "$lock_dir")" || return 1
	kpanel_system_resource_lock_path_secure "$lock_parent" directory || return 1
	if [ -e "$lock_dir" ]; then
		kpanel_system_resource_lock_path_secure "$lock_dir" directory || return 1
	else
		(umask 077; mkdir -- "$lock_dir") >/dev/null 2>&1 || return 1
	fi
	chown 0:0 "$lock_dir" >/dev/null 2>&1 && chmod 700 "$lock_dir" >/dev/null 2>&1 || return 1
	kpanel_system_resource_lock_path_secure "$lock_dir" directory 700 || return 1
	[ ! -L "$lock_file" ] || return 1
	if [ -e "$lock_file" ]; then
		kpanel_system_resource_lock_path_secure "$lock_file" file || return 1
	else
		(umask 077; set -o noclobber; : > "$lock_file") >/dev/null 2>&1 || {
			[ -e "$lock_file" ] && [ ! -L "$lock_file" ] || return 1
		}
	fi
	kpanel_system_resource_lock_path_secure "$lock_file" file || return 1
	chown 0:0 "$lock_file" >/dev/null 2>&1 && chmod 600 "$lock_file" >/dev/null 2>&1 || return 1
	kpanel_system_resource_lock_path_secure "$lock_file" file 600 || return 1
	printf '%s\n' "$lock_file"
}

kpanel_system_resource_secure_directory() {
	local path="$1"
	[ ! -L "$path" ] || return 1
	if [ -e "$path" ]; then
		[ -d "$path" ] || return 1
	else
		mkdir -- "$path" >/dev/null 2>&1 || return 1
	fi
	[ -d "$path" ] && [ ! -L "$path" ] || return 1
	chown 0:0 "$path" >/dev/null 2>&1 && chmod 700 "$path" >/dev/null 2>&1
}

kpanel_system_resource_prepare_recovery_root() {
	local state_root path mode
	state_root="$(kpanel_system_resource_state_root)" || return 1
	kpanel_system_resource_single_line "$state_root" 1024 || return 1
	kpanel_system_resource_path_has_no_symlink "$state_root" || return 1
	if [ -e "$state_root" ]; then
		[ -d "$state_root" ] && [ ! -L "$state_root" ] || return 1
	else
		mkdir -- "$state_root" >/dev/null 2>&1 || return 1
		chmod 700 "$state_root" >/dev/null 2>&1 || return 1
	fi
	chown 0:0 "$state_root" >/dev/null 2>&1 || return 1
	mode="$(stat -c '%a' "$state_root" 2>/dev/null)" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
	[ "$((8#$mode & 0022))" -eq 0 ] || return 1
	path="$state_root"
	for component in system recovery system-resource; do
		path="$path/$component"
		kpanel_system_resource_secure_directory "$path" || return 1
	done
	printf '%s\n' "$path"
}

kpanel_system_resource_persist_recovery_snapshot() {
	local snapshot_dir="$1"
	local resource="$2"
	local recovery_root destination timestamp invalid

	[[ "$resource" =~ ^(hosts|cron|firewall|traffic-shutdown|account-management|ssh-defense)$ ]] || return 1
	[ -d "$snapshot_dir" ] && [ ! -L "$snapshot_dir" ] || return 1
	invalid="$(find "$snapshot_dir" -mindepth 1 \( -type l -o ! -type f \) -print -quit 2>/dev/null)" || return 1
	[ -z "$invalid" ] || return 1
	recovery_root="$(kpanel_system_resource_prepare_recovery_root)" || return 1
	timestamp="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)" || return 1
	[[ "$timestamp" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || return 1
	destination="$(mktemp -d "$recovery_root/${timestamp}-${resource}.XXXXXX")" || return 1
	if ! chmod 700 "$destination" >/dev/null 2>&1 ||
		! cp -a -- "$snapshot_dir/." "$destination/" >/dev/null 2>&1; then
		rm -rf -- "$destination"
		return 1
	fi
	invalid="$(find "$destination" -mindepth 1 \( -type l -o ! -type f \) -print -quit 2>/dev/null)" || {
		rm -rf -- "$destination"
		return 1
	}
	if [ -n "$invalid" ] ||
		! chown -R -- 0:0 "$destination" >/dev/null 2>&1 ||
		! find "$destination" -type d -exec chmod 700 -- {} + >/dev/null 2>&1 ||
		! find "$destination" -type f -exec chmod 600 -- {} + >/dev/null 2>&1; then
		rm -rf -- "$destination"
		return 1
	fi
	rm -rf -- "$snapshot_dir" >/dev/null 2>&1 || true
	printf '%s\n' "$destination"
}

kpanel_system_resource_cron_capture() {
	local target="$1"
	local error_file="$target.error"
	local rc=0
	KPANEL_SYSTEM_RESOURCE_CRON_EXISTED=false
	LC_ALL=C crontab -l > "$target" 2>"$error_file" || rc=$?
	if [ "$rc" -eq 0 ]; then
		KPANEL_SYSTEM_RESOURCE_CRON_EXISTED=true
	elif grep -Fqi 'no crontab for' "$error_file"; then
		: > "$target" || {
			rm -f -- "$error_file"
			return 1
		}
	else
		rm -f -- "$error_file"
		return 1
	fi
	rm -f -- "$error_file"
	kpanel_system_resource_file_within_bounds "$target" 262144 512
}

kpanel_system_resource_cron_restore() {
	local backup="$1"
	local existed="$2"
	local verify="$3"

	if [ "$existed" = true ]; then
		crontab "$backup" >/dev/null 2>&1 || return 1
	else
		crontab -r >/dev/null 2>&1 || true
	fi
	kpanel_system_resource_cron_capture "$verify" || return 1
	cmp -s -- "$backup" "$verify"
}
