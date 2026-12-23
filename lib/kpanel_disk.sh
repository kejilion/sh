#!/bin/bash
# kejilion.sh module: kpanel_disk
kj_require kpanel_common || return 1

kpanel_disk_management_hex_encode() {
	local value="${1-}" encoded="" byte decimal index
	local LC_ALL=C
	for ((index = 0; index < ${#value}; index++)); do
		byte="${value:index:1}"
		printf -v decimal '%d' "'$byte"
		printf -v byte '%02x' "$decimal"
		encoded+="$byte"
	done
	printf '%s' "$encoded"
}

kpanel_disk_management_emit() {
	local status="$1" device="${2:-}" message="${3:-}" backup="${4:-}"
	case "$status" in
		applied|unchanged|failed|conflict|needs-attention|rollback-failed) ;;
		*) status=failed ;;
	esac
	[[ "$device" =~ ^[0-9]+:[0-9]+$ ]] || device=""
	printf 'KPANEL_DISK_MANAGEMENT_STATUS=%s\n' "$status"
	printf 'KPANEL_DISK_MANAGEMENT_DEVICE=%s\n' "$device"
	printf 'KPANEL_DISK_MANAGEMENT_MESSAGE_HEX=%s\n' "$(kpanel_disk_management_hex_encode "$message")"
	printf 'KPANEL_DISK_MANAGEMENT_BACKUP_HEX=%s\n' "$(kpanel_disk_management_hex_encode "$backup")"
}

kpanel_disk_management_error() {
	printf '错误: %s\n' "$1" >&2
}

kpanel_disk_management_reply() {
	local status="$1" device="$2" message="$3" backup="$4" result="$5"
	case "$status" in applied|unchanged) ;; *) kpanel_disk_management_error "$message" ;; esac
	kpanel_disk_management_emit "$status" "$device" "$message" "$backup"
	return "$result"
}

kpanel_disk_management_lock_file() {
	printf '%s\n' "/run/lock/kejilion-kpanel-disk.lock"
}

kpanel_disk_management_lock_owner_uid() {
	printf '0\n'
}

kpanel_disk_management_lock_stat_uid() {
	stat -c '%u' "$1" 2>/dev/null
}

kpanel_disk_management_lock_stat_mode() {
	stat -c '%a' "$1" 2>/dev/null
}

kpanel_disk_management_lock_stat_gid() {
	stat -c '%g' "$1" 2>/dev/null
}

kpanel_disk_management_lock_stat_links() {
	stat -c '%h' "$1" 2>/dev/null
}

kpanel_disk_management_lock_parent_secure() {
	local parent="$1" uid expected_uid gid mode numeric_mode
	[ ! -L "$parent" ] && [ -d "$parent" ] || return 1
	uid="$(kpanel_disk_management_lock_stat_uid "$parent")" || return 1
	expected_uid="$(kpanel_disk_management_lock_owner_uid)" || return 1
	[[ "$uid" =~ ^[0-9]+$ ]] && [ "$uid" = "$expected_uid" ] || return 1
	mode="$(kpanel_disk_management_lock_stat_mode "$parent")" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] || return 1
	numeric_mode=$((8#$mode))
	# A newly created private parent is 0700. Existing system-managed /run/lock
	# may be 0755/0775 or 1777; require root:root and sticky when world-writable.
	[ "$((numeric_mode & 0777))" -eq 448 ] && return 0
	gid="$(kpanel_disk_management_lock_stat_gid "$parent")" || return 1
	[[ "$gid" =~ ^[0-9]+$ ]] && [ "$gid" = 0 ] || return 1
	[ "$((numeric_mode & 0002))" -eq 0 ] || [ "$((numeric_mode & 01000))" -ne 0 ]
}

kpanel_disk_management_lock_file_secure() {
	local path="$1" uid expected_uid mode links
	[ ! -L "$path" ] && [ -f "$path" ] || return 1
	uid="$(kpanel_disk_management_lock_stat_uid "$path")" || return 1
	expected_uid="$(kpanel_disk_management_lock_owner_uid)" || return 1
	[[ "$uid" =~ ^[0-9]+$ ]] && [ "$uid" = "$expected_uid" ] || return 1
	mode="$(kpanel_disk_management_lock_stat_mode "$path")" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [ "$((8#$mode & 0777))" -eq 384 ] || return 1
	links="$(kpanel_disk_management_lock_stat_links "$path")" || return 1
	[[ "$links" =~ ^[0-9]+$ ]] && [ "$links" -eq 1 ]
}

kpanel_disk_management_prepare_lock_file() {
	local lock_file parent parent_parent created=false
	lock_file="$(kpanel_disk_management_lock_file)" || return 1
	[[ "$lock_file" = /* ]] && [[ "$lock_file" != *$'\n'* ]] && [[ "$lock_file" != *$'\r'* ]] || return 1
	parent="$(dirname -- "$lock_file")" || return 1
	[ ! -L "$parent" ] || return 1
	if [ ! -e "$parent" ]; then
		parent_parent="$(dirname -- "$parent")" || return 1
		[ -d "$parent_parent" ] && [ ! -L "$parent_parent" ] || return 1
		(umask 077; mkdir -- "$parent") >/dev/null 2>&1 || return 1
		chown 0:0 "$parent" >/dev/null 2>&1 && chmod 700 "$parent" >/dev/null 2>&1 || return 1
	fi
	kpanel_disk_management_lock_parent_secure "$parent" || return 1
	[ ! -L "$lock_file" ] || return 1
	if [ ! -e "$lock_file" ]; then
		(umask 077; set -o noclobber; : > "$lock_file") >/dev/null 2>&1 || return 1
		created=true
	fi
	[ -f "$lock_file" ] && [ ! -L "$lock_file" ] || return 1
	if [ "$created" = true ]; then
		chown 0:0 "$lock_file" >/dev/null 2>&1 && chmod 600 "$lock_file" >/dev/null 2>&1 || return 1
	fi
	kpanel_disk_management_lock_file_secure "$lock_file" || return 1
	printf '%s\n' "$lock_file"
}

kpanel_disk_management_require_commands() {
	local command_name
	for command_name in "$@"; do
		command -v "$command_name" >/dev/null 2>&1 || {
			KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE="缺少必要命令: $command_name"
			return 1
		}
	done
}

kpanel_disk_management_command_available() {
	command -v "$1" >/dev/null 2>&1
}

kpanel_disk_management_require_platform() {
	KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE=""
	if [ "${KJ_DISK_MANAGEMENT_NONINTERACTIVE:-}" != "1" ]; then
		KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE="KPanel disk-management 协议环境未启用"
		return 2
	fi
	if [ "$EUID" -ne 0 ]; then
		KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE="KPanel disk-management 协议必须以 root 运行"
		return 2
	fi
	if ! command -v uname >/dev/null 2>&1; then
		KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE="缺少必要命令: uname"
		return 1
	fi
	if [ "$(uname -s 2>/dev/null)" != Linux ]; then
		KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE="KPanel disk-management 协议仅支持 Linux"
		return 2
	fi
	kpanel_disk_management_require_commands \
		awk basename blkid chmod chown cp date dirname find findmnt flock grep lsblk mkdir mktemp \
		mount mv readlink rm rmdir sha256sum stat sync umount uname wc
}

kpanel_disk_management_path_owner_uid() {
	printf '0\n'
}

kpanel_disk_management_path_stat_uid() {
	stat -c '%u' "$1" 2>/dev/null
}

kpanel_disk_management_path_stat_mode() {
	stat -c '%a' "$1" 2>/dev/null
}

kpanel_disk_management_path_chain_secure() {
	local path="$1" expected_uid remainder current component uid mode
	local components=()
	[[ "$path" = /* ]] && [ -d "$path" ] && [ ! -L "$path" ] || return 1
	[ "$path" = / ] || kpanel_system_resource_path_has_no_symlink "$path" || return 1
	expected_uid="$(kpanel_disk_management_path_owner_uid)" || return 1
	[[ "$expected_uid" =~ ^[0-9]+$ ]] || return 1
	current=/
	remainder="${path#/}"
	IFS=/ read -r -a components <<< "$remainder"
	components=("/" "${components[@]}")
	for component in "${components[@]}"; do
		if [ "$component" != / ]; then
			[ -n "$component" ] && [ "$component" != . ] && [ "$component" != .. ] || return 1
			current="${current%/}/$component"
		fi
		[ -d "$current" ] && [ ! -L "$current" ] || return 1
		uid="$(kpanel_disk_management_path_stat_uid "$current")" || return 1
		mode="$(kpanel_disk_management_path_stat_mode "$current")" || return 1
		[[ "$uid" =~ ^[0-9]+$ ]] && [ "$uid" = "$expected_uid" ] || return 1
		[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [ "$((8#$mode & 0022))" -eq 0 ] || return 1
	done
}

kpanel_disk_management_mountpoint_path_secure() {
	local mountpoint="$1" allow_missing="$2" parent
	kpanel_system_resource_path_has_no_symlink "$mountpoint" || return 1
	if [ -e "$mountpoint" ] || [ -L "$mountpoint" ]; then
		[ -d "$mountpoint" ] && [ ! -L "$mountpoint" ] || return 1
		kpanel_disk_management_path_chain_secure "$mountpoint"
		return $?
	fi
	[ "$allow_missing" = true ] || return 1
	parent="$(dirname -- "$mountpoint")" || return 1
	kpanel_disk_management_path_chain_secure "$parent"
}

kpanel_disk_management_mountpoint_parent_secure() {
	local mountpoint="$1" allow_missing="$2" parent
	kpanel_system_resource_path_has_no_symlink "$mountpoint" || return 1
	if [ -e "$mountpoint" ] || [ -L "$mountpoint" ]; then
		[ -d "$mountpoint" ] && [ ! -L "$mountpoint" ] || return 1
	else
		[ "$allow_missing" = true ] || return 1
	fi
	parent="$(dirname -- "$mountpoint")" || return 1
	kpanel_disk_management_path_chain_secure "$parent"
}

kpanel_disk_management_decode_mountpoint() {
	local encoded="$1" decoded="" canonical pair byte decimal index protected parent leaf canonical_parent
	local LC_ALL=C
	[ -n "$encoded" ] && [ "${#encoded}" -le 8192 ] && [ "$(( ${#encoded} % 2 ))" -eq 0 ] || return 1
	[[ "$encoded" =~ ^[0-9a-fA-F]+$ ]] || return 1
	for ((index = 0; index < ${#encoded}; index += 2)); do
		pair="${encoded:index:2}"
		decimal=$((16#$pair))
		[ "$decimal" -ge 32 ] && [ "$decimal" -ne 127 ] || return 1
		printf -v byte '%b' "\\x$pair"
		decoded+="$byte"
	done
	[ -n "$decoded" ] && [[ "$decoded" = /* ]] || return 1
	[[ "$decoded" != *$'\n'* ]] && [[ "$decoded" != *$'\r'* ]] || return 1
	if [ -e "$decoded" ] || [ -L "$decoded" ]; then
		canonical="$(readlink -f -- "$decoded" 2>/dev/null)" || return 1
	else
		parent="$(dirname -- "$decoded")" || return 1
		leaf="$(basename -- "$decoded")" || return 1
		[ -n "$leaf" ] && [ "$leaf" != . ] && [ "$leaf" != .. ] || return 1
		canonical_parent="$(readlink -f -- "$parent" 2>/dev/null)" || return 1
		[ -d "$canonical_parent" ] && [ ! -L "$canonical_parent" ] || return 1
		canonical="${canonical_parent%/}/$leaf"
	fi
	[ "$canonical" = "$decoded" ] || return 1
	[ "$decoded" != / ] || return 1
	for protected in /boot /boot/efi /home /var/lib/kejilion-panel /home/docker; do
		case "$decoded" in "$protected"|"$protected"/*) return 1 ;; esac
		case "$protected" in "$decoded"/*) return 1 ;; esac
	done
	KPANEL_DISK_MANAGEMENT_MOUNTPOINT="$decoded"
	KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX="$(kpanel_disk_management_hex_encode "$decoded")"
}

kpanel_disk_management_is_block_device() {
	[ -b "$1" ]
}

kpanel_disk_management_resolve_device() {
	local requested="$1" output line device_id device_path extra resolved verify matches=0 invalid=false
	[[ "$requested" =~ ^[0-9]+:[0-9]+$ ]] || return 2
	output="$(lsblk --noheadings --raw --paths --output MAJ:MIN,PATH 2>/dev/null)" || return 1
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		device_id=""; device_path=""; extra=""
		read -r device_id device_path extra <<< "$line"
		if [ -n "$extra" ] || [[ ! "$device_id" =~ ^[0-9]+:[0-9]+$ ]] || [[ "$device_path" != /dev/* ]]; then
			invalid=true
			continue
		fi
		if [ "$device_id" = "$requested" ]; then
			matches=$((matches + 1))
			KPANEL_DISK_MANAGEMENT_LISTED_PATH="$device_path"
		fi
	done <<< "$output"
	[ "$invalid" = false ] && [ "$matches" -eq 1 ] || return 1
	resolved="$(readlink -f -- "$KPANEL_DISK_MANAGEMENT_LISTED_PATH" 2>/dev/null)" || return 1
	[[ "$resolved" = /dev/* ]] && kpanel_disk_management_is_block_device "$resolved" || return 1
	verify="$(lsblk --nodeps --noheadings --raw --output MAJ:MIN -- "$resolved" 2>/dev/null)" || return 1
	[ "$verify" = "$requested" ] || return 1
	KPANEL_DISK_MANAGEMENT_DEVICE_PATH="$resolved"
	KPANEL_DISK_MANAGEMENT_DEVICE_ID="$requested"
}

kpanel_disk_management_lsblk_value() {
	local path="$1" column="$2" value
	case "$column" in TYPE|RO|FSTYPE) ;; *) return 1 ;; esac
	value="$(lsblk --nodeps --noheadings --raw --output "$column" -- "$path" 2>/dev/null)" || return 1
	[[ "$value" != *$'\n'* ]] && [[ "$value" != *$'\r'* ]] || return 1
	printf '%s' "$value"
}

kpanel_disk_management_swaps_file() {
	printf '%s\n' "/proc/swaps"
}

kpanel_disk_management_device_is_active_swap() {
	local device="$1" swaps source rest resolved
	swaps="$(kpanel_disk_management_swaps_file)" || return 2
	[ -r "$swaps" ] || return 2
	while read -r source rest; do
		[ -n "$source" ] || continue
		[ "$source" != Filename ] || continue
		case "$source" in
			/dev/*)
				resolved="$(readlink -f -- "$source" 2>/dev/null)" || return 2
				[ "$resolved" != "$device" ] || return 0
				;;
		esac
	done < "$swaps"
	return 1
}

kpanel_disk_management_validate_device_common() {
	local type ro fstype probed probe_rc swap_rc
	type="$(kpanel_disk_management_lsblk_value "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" TYPE)" || return 1
	ro="$(kpanel_disk_management_lsblk_value "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" RO)" || return 1
	fstype="$(kpanel_disk_management_lsblk_value "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" FSTYPE)" || return 1
	[[ "$type" =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
	[[ "$ro" =~ ^[01]$ ]] || return 1
	[ -z "$fstype" ] || [[ "$fstype" =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
	probed="$(blkid -p -c /dev/null -s TYPE -o value "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" 2>/dev/null)"
	probe_rc=$?
	case "$probe_rc" in
		0)
			[[ "$probed" =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
			fstype="$probed"
			;;
		2) [ -z "$fstype" ] || return 1 ;;
		*) return 1 ;;
	esac
	[ "$ro" = 0 ] || return 3
	[ "$fstype" != swap ] || return 3
	kpanel_disk_management_device_is_active_swap "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH"
	swap_rc=$?
	[ "$swap_rc" -ne 0 ] || return 3
	[ "$swap_rc" -eq 1 ] || return 1
	KPANEL_DISK_MANAGEMENT_DEVICE_TYPE="$type"
	KPANEL_DISK_MANAGEMENT_FSTYPE="$fstype"
}

kpanel_disk_management_device_is_leaf() {
	local path="$1" expected="$2" output line count=0
	output="$(lsblk --noheadings --raw --output MAJ:MIN -- "$path" 2>/dev/null)" || return 2
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		[[ "$line" =~ ^[0-9]+:[0-9]+$ ]] || return 2
		[ "$count" -ne 0 ] || [ "$line" = "$expected" ] || return 2
		count=$((count + 1))
	done <<< "$output"
	[ "$count" -eq 1 ]
}

kpanel_disk_management_holders_dir() {
	printf '/sys/dev/block/%s/holders\n' "$1"
}

kpanel_disk_management_device_has_holders() {
	local device_id="$1" directory first
	directory="$(kpanel_disk_management_holders_dir "$device_id")" || return 2
	[ -d "$directory" ] || return 2
	first="$(find "$directory" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" || return 2
	[ -n "$first" ]
}

kpanel_disk_management_mount_ids() {
	local output line
	output="$(findmnt --kernel --raw --noheadings --output MAJ:MIN 2>/dev/null)" || return 2
	[ -n "$output" ] || return 2
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		[[ "$line" =~ ^[0-9]+:[0-9]+$ ]] || return 2
		printf '%s\n' "$line"
	done <<< "$output"
}

kpanel_disk_management_device_is_mounted() {
	local requested="$1" output line
	output="$(kpanel_disk_management_mount_ids)" || return 2
	while IFS= read -r line; do
		[ "$line" != "$requested" ] || return 0
	done <<< "$output"
	return 1
}

kpanel_disk_management_target_device() {
	local mountpoint="$1" output rc
	output="$(findmnt --kernel --raw --noheadings --output MAJ:MIN --mountpoint "$mountpoint" 2>/dev/null)"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		[ "$rc" -eq 1 ] && [ -z "$output" ] && return 1
		return 2
	fi
	[[ "$output" =~ ^[0-9]+:[0-9]+$ ]] || return 2
	printf '%s' "$output"
}

kpanel_disk_management_require_leaf_unmounted() {
	local leaf_rc holders_rc mounted_rc
	kpanel_disk_management_device_is_leaf "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" "$KPANEL_DISK_MANAGEMENT_DEVICE_ID"
	leaf_rc=$?
	[ "$leaf_rc" -eq 0 ] || { [ "$leaf_rc" -eq 1 ] && return 3; return 1; }
	kpanel_disk_management_device_has_holders "$KPANEL_DISK_MANAGEMENT_DEVICE_ID"
	holders_rc=$?
	[ "$holders_rc" -ne 0 ] || return 3
	[ "$holders_rc" -eq 1 ] || return 1
	kpanel_disk_management_device_is_mounted "$KPANEL_DISK_MANAGEMENT_DEVICE_ID"
	mounted_rc=$?
	[ "$mounted_rc" -ne 0 ] || return 3
	[ "$mounted_rc" -eq 1 ] || return 1
}

kpanel_disk_management_fstab_file() {
	printf '%s\n' "/etc/fstab"
}

kpanel_disk_management_state_root() {
	printf '%s/system/disk-management\n' "$(kpanel_system_resource_state_root)"
}

kpanel_disk_management_prepare_state_subdir() {
	local name="$1" root path
	case "$name" in mountpoints|recovery) ;; *) return 1 ;; esac
	root="$(kpanel_disk_management_state_root)" || return 1
	[[ "$root" = /* ]] && [ "$root" != / ] || return 1
	kpanel_system_resource_path_has_no_symlink "$root" || return 1
	if [ ! -e "$root" ]; then
		(umask 077; mkdir -p -- "$root") >/dev/null 2>&1 || return 1
	fi
	kpanel_system_resource_path_has_no_symlink "$root" &&
		kpanel_system_resource_secure_directory "$root" || return 1
	path="$root/$name"
	kpanel_system_resource_path_has_no_symlink "$path" || return 1
	if [ ! -e "$path" ]; then
		(umask 077; mkdir -- "$path") >/dev/null 2>&1 || return 1
	fi
	kpanel_system_resource_path_has_no_symlink "$path" &&
		kpanel_system_resource_secure_directory "$path" || return 1
	printf '%s\n' "$path"
}

kpanel_disk_management_fstab_escape() {
	local value="$1"
	value="${value//\\/\\134}"
	value="${value// /\\040}"
	printf '%s' "$value"
}

kpanel_disk_management_persistence_source() {
	local path="$1" value rc
	value="$(blkid -c /dev/null -s UUID -o value "$path" 2>/dev/null)"
	rc=$?
	if [ "$rc" -eq 0 ]; then
		[[ "$value" =~ ^[A-Za-z0-9._:+-]+$ ]] || return 1
		KPANEL_DISK_MANAGEMENT_PERSISTENCE_SOURCE="UUID=$value"
		return 0
	fi
	[ "$rc" -eq 2 ] || return 1
	value="$(blkid -c /dev/null -s PARTUUID -o value "$path" 2>/dev/null)"
	rc=$?
	if [ "$rc" -eq 0 ]; then
		[[ "$value" =~ ^[A-Za-z0-9._:+-]+$ ]] || return 1
		KPANEL_DISK_MANAGEMENT_PERSISTENCE_SOURCE="PARTUUID=$value"
		return 0
	fi
	[ "$rc" -eq 2 ] || return 1
	return 2
}

kpanel_disk_management_probe_fstype() {
	local path="$1" value
	value="$(blkid -p -c /dev/null -s TYPE -o value "$path" 2>/dev/null)" || return 1
	[[ "$value" =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
	printf '%s' "$value"
}

kpanel_disk_management_cleanup_incomplete_backup() {
	local snapshot="$1"
	[ -d "$snapshot" ] && [ ! -L "$snapshot" ] || return 1
	rm -f -- "$snapshot/fstab" "$snapshot/mode" "$snapshot/owner" >/dev/null 2>&1 || return 1
	rmdir -- "$snapshot" >/dev/null 2>&1
}

kpanel_disk_management_fstab_backup_valid() (
	local snapshot="$1" recovery="$2" name expected_uid uid mode links entry count=0 file saved_mode saved_owner
	local entries=()
	[ "$(dirname -- "$snapshot")" = "$recovery" ] || return 1
	name="${snapshot##*/}"
	[[ "$name" =~ ^[0-9]{8}T[0-9]{6}Z-fstab\.[A-Za-z0-9]{6}$ ]] || return 1
	kpanel_system_resource_path_has_no_symlink "$snapshot" || return 1
	[ -d "$snapshot" ] && [ ! -L "$snapshot" ] || return 1
	expected_uid="$(kpanel_disk_management_path_owner_uid)" || return 1
	uid="$(kpanel_disk_management_path_stat_uid "$snapshot")" || return 1
	mode="$(kpanel_disk_management_path_stat_mode "$snapshot")" || return 1
	[[ "$expected_uid" =~ ^[0-9]+$ ]] && [ "$uid" = "$expected_uid" ] || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [ "$((8#$mode & 0777))" -eq 448 ] || return 1
	shopt -s nullglob dotglob
	entries=("$snapshot"/*)
	for entry in "${entries[@]}"; do
		case "$entry" in
			"$snapshot/fstab"|"$snapshot/mode"|"$snapshot/owner") ;;
			*) return 1 ;;
		esac
		count=$((count + 1))
	done
	[ "$count" -eq 3 ] || return 1
	for file in "$snapshot/fstab" "$snapshot/mode" "$snapshot/owner"; do
		[ -f "$file" ] && [ ! -L "$file" ] || return 1
		uid="$(kpanel_disk_management_path_stat_uid "$file")" || return 1
		mode="$(kpanel_disk_management_path_stat_mode "$file")" || return 1
		links="$(kpanel_disk_management_lock_stat_links "$file")" || return 1
		[ "$uid" = "$expected_uid" ] && [[ "$mode" =~ ^[0-7]{3,4}$ ]] && [[ "$links" =~ ^[0-9]+$ ]] &&
			[ "$((8#$mode & 0777))" -eq 384 ] && [ "$links" -eq 1 ] || return 1
	done
	kpanel_system_resource_file_within_bounds "$snapshot/fstab" 1048576 16384 || return 1
	saved_mode="$(<"$snapshot/mode")" || return 1
	saved_owner="$(<"$snapshot/owner")" || return 1
	[[ "$saved_mode" =~ ^[0-7]{3,4}$ ]] && [[ "$saved_owner" =~ ^[0-9]+:[0-9]+$ ]]
)

kpanel_disk_management_remove_fstab_backup() {
	local snapshot="$1" recovery="$2"
	kpanel_disk_management_fstab_backup_valid "$snapshot" "$recovery" || return 1
	rm -f -- "$snapshot/fstab" "$snapshot/mode" "$snapshot/owner" >/dev/null 2>&1 || return 1
	rmdir -- "$snapshot" >/dev/null 2>&1
}

kpanel_disk_management_prune_fstab_backups() (
	local limit="$1" protected="${2:-}" recovery="${3:-}" entry remaining index=0
	local entries=()
	local LC_ALL=C
	[[ "$limit" =~ ^[0-9]+$ ]] || return 1
	[ -n "$recovery" ] || recovery="$(kpanel_disk_management_prepare_state_subdir recovery)" || return 1
	[ -d "$recovery" ] && [ ! -L "$recovery" ] || return 1
	shopt -s nullglob dotglob
	entries=("$recovery"/*)
	for entry in "${entries[@]}"; do
		kpanel_disk_management_fstab_backup_valid "$entry" "$recovery" || return 1
	done
	if [ -n "$protected" ]; then
		kpanel_disk_management_fstab_backup_valid "$protected" "$recovery" || return 1
	fi
	remaining="${#entries[@]}"
	while [ "$remaining" -gt "$limit" ]; do
		[ "$index" -lt "${#entries[@]}" ] || return 1
		entry="${entries[$index]}"
		index=$((index + 1))
		[ "$entry" != "$protected" ] || continue
		kpanel_disk_management_remove_fstab_backup "$entry" "$recovery" || return 1
		remaining=$((remaining - 1))
	done
)

kpanel_disk_management_create_fstab_backup() {
	local fstab="$1" recovery timestamp snapshot mode owner
	recovery="$(kpanel_disk_management_prepare_state_subdir recovery)" || return 1
	kpanel_disk_management_prune_fstab_backups 15 "" "$recovery" || return 1
	timestamp="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null)" || return 1
	[[ "$timestamp" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || return 1
	snapshot="$(mktemp -d "$recovery/${timestamp}-fstab.XXXXXX")" || return 1
	chmod 700 "$snapshot" >/dev/null 2>&1 && chown 0:0 "$snapshot" >/dev/null 2>&1 || {
		kpanel_disk_management_cleanup_incomplete_backup "$snapshot" >/dev/null 2>&1 || true
		return 1
	}
	mode="$(stat -c '%a' "$fstab" 2>/dev/null)" || { kpanel_disk_management_cleanup_incomplete_backup "$snapshot"; return 1; }
	owner="$(stat -c '%u:%g' "$fstab" 2>/dev/null)" || { kpanel_disk_management_cleanup_incomplete_backup "$snapshot"; return 1; }
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [[ "$owner" =~ ^[0-9]+:[0-9]+$ ]] || {
		kpanel_disk_management_cleanup_incomplete_backup "$snapshot" >/dev/null 2>&1 || true
		return 1
	}
	cp -- "$fstab" "$snapshot/fstab" >/dev/null 2>&1 &&
		printf '%s\n' "$mode" > "$snapshot/mode" &&
		printf '%s\n' "$owner" > "$snapshot/owner" || {
		kpanel_disk_management_cleanup_incomplete_backup "$snapshot" >/dev/null 2>&1 || true
		return 1
	}
	chown 0:0 "$snapshot/fstab" "$snapshot/mode" "$snapshot/owner" >/dev/null 2>&1 &&
		chmod 600 "$snapshot/fstab" "$snapshot/mode" "$snapshot/owner" >/dev/null 2>&1 &&
		sync -f "$snapshot/fstab" >/dev/null 2>&1 && sync -f "$snapshot" >/dev/null 2>&1 || {
		kpanel_disk_management_cleanup_incomplete_backup "$snapshot" >/dev/null 2>&1 || true
		return 1
	}
	kpanel_disk_management_fstab_backup_valid "$snapshot" "$recovery" || {
		kpanel_disk_management_cleanup_incomplete_backup "$snapshot" >/dev/null 2>&1 || true
		return 1
	}
	printf '%s\n' "$snapshot"
}

kpanel_disk_management_restore_fstab() {
	local fstab="$1" snapshot="$2" directory temporary mode owner recovery
	recovery="$(kpanel_disk_management_prepare_state_subdir recovery)" || return 1
	kpanel_disk_management_fstab_backup_valid "$snapshot" "$recovery" || return 1
	mode="$(<"$snapshot/mode")" || return 1
	owner="$(<"$snapshot/owner")" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [[ "$owner" =~ ^[0-9]+:[0-9]+$ ]] || return 1
	directory="$(dirname -- "$fstab")" || return 1
	temporary="$(mktemp "$directory/.fstab.kpanel-restore.XXXXXX")" || return 1
	cp -- "$snapshot/fstab" "$temporary" >/dev/null 2>&1 &&
		chown "$owner" "$temporary" >/dev/null 2>&1 && chmod "$mode" "$temporary" >/dev/null 2>&1 &&
		findmnt --verify --tab-file "$temporary" >&2 && sync -f "$temporary" >/dev/null 2>&1 &&
		mv -f -- "$temporary" "$fstab" >/dev/null 2>&1 && sync -f "$fstab" >/dev/null 2>&1 &&
		sync -f "$directory" >/dev/null 2>&1 || {
		rm -f -- "$temporary" >/dev/null 2>&1
		return 1
	}
	findmnt --verify --tab-file "$fstab" >&2
}

kpanel_disk_management_fstab_transaction() {
	local operation="$1" source="$2" mountpoint="$3" fstype="$4"
	local fstab directory escaped_target desired="" pass_number=0 analysis exact desired_count conflict extra temporary backup uid mode
	KPANEL_DISK_MANAGEMENT_FSTAB_CHANGED=false
	KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP=""
	KPANEL_DISK_MANAGEMENT_FSTAB_ROLLBACK_FAILED=false
	case "$operation" in ensure|remove) ;; *) return 1 ;; esac
	[[ "$source" =~ ^(UUID|PARTUUID)=[A-Za-z0-9._:+-]+$ ]] || return 1
	if [ "$operation" = ensure ]; then
		[[ "$fstype" =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
	fi
	fstab="$(kpanel_disk_management_fstab_file)" || return 1
	[ -f "$fstab" ] && [ ! -L "$fstab" ] || return 1
	kpanel_system_resource_path_has_no_symlink "$fstab" || return 1
	kpanel_system_resource_file_within_bounds "$fstab" 1048576 16384 || return 1
	uid="$(kpanel_disk_management_path_stat_uid "$fstab")" || return 1
	mode="$(kpanel_disk_management_path_stat_mode "$fstab")" || return 1
	[ "$uid" = "$(kpanel_disk_management_path_owner_uid)" ] && [[ "$mode" =~ ^[0-7]{3,4}$ ]] &&
		[ "$((8#$mode & 0022))" -eq 0 ] || return 1
	directory="$(dirname -- "$fstab")" || return 1
	[ -d "$directory" ] && [ ! -L "$directory" ] || return 1
	escaped_target="$(kpanel_disk_management_fstab_escape "$mountpoint")" || return 1
	case "$fstype" in ext2|ext3|ext4) pass_number=2 ;; esac
	desired="$source $escaped_target $fstype defaults,nofail 0 $pass_number"
	analysis="$(awk -v source="$source" -v target="$escaped_target" -v desired="$desired" -v operation="$operation" '
		BEGIN { exact=0; desired_count=0; conflict=0 }
		{
			active=($0 !~ /^[[:space:]]*#/ && $0 !~ /^[[:space:]]*$/)
			if (active && NF >= 2) {
				if ($1 == source && $2 == target) {
					exact++
					if ($0 == desired) desired_count++
				} else if ($2 == target || (operation == "ensure" && $1 == source)) {
					conflict=1
				}
			}
		}
		END { printf "%d %d %d\n", exact, desired_count, conflict }
	' "$fstab" 2>/dev/null)" || return 1
	read -r exact desired_count conflict extra <<< "$analysis"
	[ -z "$extra" ] && [[ "$exact" =~ ^[0-9]+$ ]] && [[ "$desired_count" =~ ^[0-9]+$ ]] &&
		[[ "$conflict" =~ ^[01]$ ]] || return 1
	[ "$conflict" -eq 0 ] || return 2
	findmnt --verify --tab-file "$fstab" >&2 || return 1
	kpanel_disk_management_prune_fstab_backups 16 || return 1
	if [ "$operation" = ensure ] && [ "$exact" -eq 1 ] && [ "$desired_count" -eq 1 ]; then
		return 0
	fi
	if [ "$operation" = remove ] && [ "$exact" -eq 0 ]; then
		return 0
	fi
	temporary="$(mktemp "$directory/.fstab.kpanel.XXXXXX")" || return 1
	awk -v source="$source" -v target="$escaped_target" '
		{
			active=($0 !~ /^[[:space:]]*#/ && $0 !~ /^[[:space:]]*$/)
			if (active && NF >= 2 && $1 == source && $2 == target) next
			print
		}
	' "$fstab" > "$temporary" || { rm -f -- "$temporary"; return 1; }
	if [ "$operation" = ensure ]; then
		printf '%s\n' "$desired" >> "$temporary" || { rm -f -- "$temporary"; return 1; }
	fi
	kpanel_system_resource_copy_identity "$fstab" "$temporary" || { rm -f -- "$temporary"; return 1; }
	findmnt --verify --tab-file "$temporary" >&2 || { rm -f -- "$temporary"; return 1; }
	backup="$(kpanel_disk_management_create_fstab_backup "$fstab")" || { rm -f -- "$temporary"; return 1; }
	KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP="$backup"
	if ! sync -f "$temporary" >/dev/null 2>&1 ||
		! mv -f -- "$temporary" "$fstab" >/dev/null 2>&1 ||
		! sync -f "$fstab" >/dev/null 2>&1 ||
		! sync -f "$directory" >/dev/null 2>&1 ||
		! findmnt --verify --tab-file "$fstab" >&2; then
		rm -f -- "$temporary" >/dev/null 2>&1
		if ! kpanel_disk_management_restore_fstab "$fstab" "$backup"; then
			KPANEL_DISK_MANAGEMENT_FSTAB_ROLLBACK_FAILED=true
		fi
		return 1
	fi
	KPANEL_DISK_MANAGEMENT_FSTAB_CHANGED=true
}

kpanel_disk_management_mountpoint_marker_path() {
	local mountpoint="$1" directory digest
	directory="$(kpanel_disk_management_prepare_state_subdir mountpoints)" || return 1
	digest="$(printf '%s' "$mountpoint" | sha256sum 2>/dev/null | awk '{print $1}')" || return 1
	[[ "$digest" =~ ^[0-9a-f]{64}$ ]] || return 1
	printf '%s/%s.mountpoint\n' "$directory" "$digest"
}

kpanel_disk_management_marker_valid() {
	local marker="$1" device_id="$2" mountpoint_hex="$3" uid mode links
	[ -f "$marker" ] && [ ! -L "$marker" ] || return 1
	uid="$(kpanel_disk_management_path_stat_uid "$marker")" || return 1
	mode="$(kpanel_disk_management_path_stat_mode "$marker")" || return 1
	links="$(kpanel_disk_management_lock_stat_links "$marker")" || return 1
	[ "$uid" = "$(kpanel_disk_management_path_owner_uid)" ] && [[ "$mode" =~ ^[0-7]{3,4}$ ]] &&
		[[ "$links" =~ ^[0-9]+$ ]] && [ "$((8#$mode & 0777))" -eq 384 ] && [ "$links" -eq 1 ] || return 1
	kpanel_system_resource_file_within_bounds "$marker" 8192 8 || return 1
	grep -Fqx 'protocol=1' "$marker" &&
		grep -Fqx "device=$device_id" "$marker" &&
		grep -Fqx "mountpoint_hex=$mountpoint_hex" "$marker"
}

kpanel_disk_management_record_mountpoint() {
	local device_id="$1" mountpoint="$2" mountpoint_hex="$3" marker directory temporary
	marker="$(kpanel_disk_management_mountpoint_marker_path "$mountpoint")" || return 1
	directory="$(dirname -- "$marker")" || return 1
	[ ! -L "$marker" ] || return 1
	if [ -e "$marker" ]; then
		kpanel_disk_management_marker_valid "$marker" "$device_id" "$mountpoint_hex"
		return $?
	fi
	temporary="$(mktemp "$directory/.mountpoint.XXXXXX")" || return 1
	printf 'protocol=1\ndevice=%s\nmountpoint_hex=%s\n' "$device_id" "$mountpoint_hex" > "$temporary" || {
		rm -f -- "$temporary"
		return 1
	}
	chown 0:0 "$temporary" >/dev/null 2>&1 && chmod 600 "$temporary" >/dev/null 2>&1 &&
		sync -f "$temporary" >/dev/null 2>&1 && mv -f -- "$temporary" "$marker" >/dev/null 2>&1 &&
		sync -f "$directory" >/dev/null 2>&1 || {
		rm -f -- "$temporary"
		return 1
	}
	kpanel_disk_management_marker_valid "$marker" "$device_id" "$mountpoint_hex"
}

kpanel_disk_management_forget_mountpoint() {
	local device_id="$1" mountpoint="$2" mountpoint_hex="$3" marker directory content
	marker="$(kpanel_disk_management_mountpoint_marker_path "$mountpoint" 2>/dev/null)" || return 0
	kpanel_disk_management_marker_valid "$marker" "$device_id" "$mountpoint_hex" || return 0
	[ -d "$mountpoint" ] && [ ! -L "$mountpoint" ] || return 0
	content="$(find "$mountpoint" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" || return 0
	[ -z "$content" ] || return 0
	rmdir -- "$mountpoint" >/dev/null 2>&1 || return 0
	directory="$(dirname -- "$marker")" || return 0
	rm -f -- "$marker" >/dev/null 2>&1 || return 0
	sync -f "$directory" >/dev/null 2>&1 || true
}

kpanel_disk_management_cleanup_new_mountpoint() {
	local device_id="$1" mountpoint="$2" mountpoint_hex="$3" marker
	marker="$(kpanel_disk_management_mountpoint_marker_path "$mountpoint" 2>/dev/null || true)"
	if [ -n "$marker" ] && kpanel_disk_management_marker_valid "$marker" "$device_id" "$mountpoint_hex"; then
		rm -f -- "$marker" >/dev/null 2>&1 || true
	fi
	[ -d "$mountpoint" ] && [ ! -L "$mountpoint" ] && rmdir -- "$mountpoint" >/dev/null 2>&1 || true
}

kpanel_disk_management_prepare_device() {
	local device_id="$1" rc
	KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE=""
	kpanel_disk_management_resolve_device "$device_id"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE="无法按 MAJ:MIN 唯一解析安全块设备"
		return 1
	fi
	kpanel_disk_management_validate_device_common
	rc=$?
	case "$rc" in
		0) return 0 ;;
		3)
			KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE="设备为只读设备或 Swap，拒绝操作"
			return 3
			;;
		*)
			KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE="无法可靠读取设备属性"
			return 1
			;;
	esac
}

kpanel_disk_management_require_safe_leaf() {
	local rc
	kpanel_disk_management_require_leaf_unmounted
	rc=$?
	case "$rc" in
		0) return 0 ;;
		3)
			KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE="设备已挂载、存在子设备或仍被 holder 使用"
			return 3
			;;
		*)
			KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE="无法可靠确认设备拓扑或挂载状态"
			return 1
			;;
	esac
}

kpanel_disk_management_rollback_live_mount() {
	local device_id="$1" mountpoint="$2" created="$3" mountpoint_hex="$4" target rc
	target="$(kpanel_disk_management_target_device "$mountpoint")"
	rc=$?
	if [ "$rc" -eq 0 ]; then
		[ "$target" = "$device_id" ] || return 1
		umount -- "$mountpoint" >&2 || return 1
		target="$(kpanel_disk_management_target_device "$mountpoint")"
		rc=$?
		[ "$rc" -eq 1 ] || return 1
	elif [ "$rc" -ne 1 ]; then
		return 1
	fi
	if [ "$created" = true ]; then
		kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$mountpoint" "$mountpoint_hex"
	fi
}

kpanel_disk_management_restore_live_mount() {
	local device_id="$1" device_path="$2" mountpoint="$3" target rc
	mount --source "$device_path" --target "$mountpoint" >&2 || return 1
	target="$(kpanel_disk_management_target_device "$mountpoint")"
	rc=$?
	[ "$rc" -eq 0 ] && [ "$target" = "$device_id" ]
}

kpanel_disk_management_mount_action() {
	local device_id="$1" mountpoint_hex="$2" persist="$3"
	local rc target mounted_rc content parent created=false source_rc fstab_rc backup=""
	if ! kpanel_disk_management_decode_mountpoint "$mountpoint_hex"; then
		kpanel_disk_management_reply failed "$device_id" "挂载点编码、规范路径或保护路径校验失败" "" 2
		return $?
	fi
	if ! kpanel_disk_management_mountpoint_parent_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" true; then
		kpanel_disk_management_reply needs-attention "$device_id" "挂载点路径包含符号链接、非 root 目录或可被非 root 写入" "" 3
		return $?
	fi
	kpanel_disk_management_prepare_device "$device_id"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	[ -n "$KPANEL_DISK_MANAGEMENT_FSTYPE" ] || {
		kpanel_disk_management_reply needs-attention "$device_id" "设备没有可挂载的已知文件系统" "" 3
		return $?
	}
	case "$KPANEL_DISK_MANAGEMENT_FSTYPE" in
		swap|LVM2_member|linux_raid_member|crypto_LUKS|zfs_member)
			kpanel_disk_management_reply needs-attention "$device_id" "设备签名不是可直接挂载的文件系统" "" 3
			return $?
			;;
	esac
	target="$(kpanel_disk_management_target_device "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT")"
	rc=$?
	if [ "$rc" -eq 0 ]; then
		[ "$target" = "$device_id" ] || {
			kpanel_disk_management_reply needs-attention "$device_id" "目标已被其他设备占用" "" 3
			return $?
		}
		if [ "$persist" = 1 ]; then
			kpanel_disk_management_persistence_source "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH"
			source_rc=$?
			if [ "$source_rc" -ne 0 ]; then
				if [ "$source_rc" -eq 2 ]; then
					kpanel_disk_management_reply needs-attention "$device_id" "设备缺少 UUID/PARTUUID，无法安全持久化" "" 3
				else
					kpanel_disk_management_reply failed "$device_id" "无法读取设备持久化标识" "" 1
				fi
				return $?
			fi
			kpanel_disk_management_fstab_transaction ensure "$KPANEL_DISK_MANAGEMENT_PERSISTENCE_SOURCE" \
				"$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_FSTYPE"
			fstab_rc=$?
			backup="$KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP"
			if [ "$fstab_rc" -ne 0 ]; then
				if [ "$KPANEL_DISK_MANAGEMENT_FSTAB_ROLLBACK_FAILED" = true ]; then
					kpanel_disk_management_reply rollback-failed "$device_id" "fstab 更新失败且配置回滚失败，需要人工恢复" "$backup" 4
				elif [ "$fstab_rc" -eq 2 ]; then
					kpanel_disk_management_reply needs-attention "$device_id" "fstab 存在设备或挂载点冲突" "$backup" 3
				else
					kpanel_disk_management_reply failed "$device_id" "fstab 持久化失败，原有实时挂载保持不变" "$backup" 1
				fi
				return $?
			fi
			if [ "$KPANEL_DISK_MANAGEMENT_FSTAB_CHANGED" = true ]; then
				kpanel_disk_management_reply applied "$device_id" "实时挂载未变化，持久化配置已应用" "$backup" 0
			else
				kpanel_disk_management_reply unchanged "$device_id" "设备已经按目标挂载并持久化" "" 0
			fi
			return $?
		fi
		kpanel_disk_management_reply unchanged "$device_id" "设备已经按目标挂载" "" 0
		return $?
	elif [ "$rc" -ne 1 ]; then
		kpanel_disk_management_reply failed "$device_id" "无法可靠读取目标挂载状态" "" 1
		return $?
	fi
	if ! kpanel_disk_management_mountpoint_path_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" true; then
		kpanel_disk_management_reply needs-attention "$device_id" "未挂载目标不是 root 独占的安全目录路径" "" 3
		return $?
	fi
	kpanel_disk_management_device_is_mounted "$device_id"
	mounted_rc=$?
	if [ "$mounted_rc" -eq 0 ]; then
		kpanel_disk_management_reply needs-attention "$device_id" "设备已挂载在其他目标，拒绝重复挂载" "" 3
		return $?
	elif [ "$mounted_rc" -ne 1 ]; then
		kpanel_disk_management_reply failed "$device_id" "无法可靠读取设备挂载状态" "" 1
		return $?
	fi
	if [ -e "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" ] || [ -L "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" ]; then
		[ -d "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" ] && [ ! -L "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" ] || {
			kpanel_disk_management_reply needs-attention "$device_id" "目标不是安全的真实目录" "" 3
			return $?
		}
	else
		parent="$(dirname -- "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT")" || {
			kpanel_disk_management_reply failed "$device_id" "无法解析挂载点父目录" "" 1
			return $?
		}
		[ -d "$parent" ] && [ ! -L "$parent" ] || {
			kpanel_disk_management_reply needs-attention "$device_id" "挂载点父目录不存在或不安全" "" 3
			return $?
		}
		if ! (umask 077; mkdir -- "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT") >/dev/null 2>&1; then
			kpanel_disk_management_reply failed "$device_id" "创建挂载点失败" "" 1
			return $?
		fi
		created=true
		if ! chown 0:0 "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" >/dev/null 2>&1 ||
			! chmod 700 "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" >/dev/null 2>&1; then
			kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
			kpanel_disk_management_reply failed "$device_id" "无法设置新挂载点安全属性" "" 1
			return $?
		fi
		if ! kpanel_disk_management_mountpoint_path_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
			kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
			kpanel_disk_management_reply failed "$device_id" "新挂载点安全属性复核失败" "" 1
			return $?
		fi
		if ! kpanel_disk_management_record_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"; then
			kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
			kpanel_disk_management_reply failed "$device_id" "无法记录 KPanel 创建的挂载点" "" 1
			return $?
		fi
	fi
	content="$(find "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" || {
		[ "$created" = true ] && kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
		kpanel_disk_management_reply failed "$device_id" "无法安全检查挂载点内容" "" 1
		return $?
	}
	if [ -n "$content" ]; then
		[ "$created" = true ] && kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
		kpanel_disk_management_reply needs-attention "$device_id" "挂载点非空，拒绝覆盖现有内容" "" 3
		return $?
	fi
	if [ "$persist" = 1 ]; then
		kpanel_disk_management_persistence_source "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH"
		source_rc=$?
		if [ "$source_rc" -ne 0 ]; then
			[ "$created" = true ] && kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
			if [ "$source_rc" -eq 2 ]; then
				kpanel_disk_management_reply needs-attention "$device_id" "设备缺少 UUID/PARTUUID，无法安全持久化" "" 3
			else
				kpanel_disk_management_reply failed "$device_id" "无法读取设备持久化标识" "" 1
			fi
			return $?
		fi
	fi
	if ! kpanel_disk_management_mountpoint_path_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
		[ "$created" = true ] && kpanel_disk_management_cleanup_new_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
		kpanel_disk_management_reply needs-attention "$device_id" "挂载前安全复核失败" "" 3
		return $?
	fi
	if ! mount --source "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" --target "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" >&2; then
		if kpanel_disk_management_rollback_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$created" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"; then
			kpanel_disk_management_reply failed "$device_id" "挂载命令失败，未保留部分状态" "" 1
		else
			kpanel_disk_management_reply rollback-failed "$device_id" "挂载命令失败且无法确认或清理部分挂载" "" 4
		fi
		return $?
	fi
	if ! kpanel_disk_management_mountpoint_parent_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
		if kpanel_disk_management_rollback_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$created" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"; then
			kpanel_disk_management_reply failed "$device_id" "挂载后安全属性复核失败，已回滚" "" 1
		else
			kpanel_disk_management_reply rollback-failed "$device_id" "挂载后安全属性复核失败且回滚失败" "" 4
		fi
		return $?
	fi
	target="$(kpanel_disk_management_target_device "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT")"
	rc=$?
	if [ "$rc" -ne 0 ] || [ "$target" != "$device_id" ]; then
		if kpanel_disk_management_rollback_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$created" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"; then
			kpanel_disk_management_reply failed "$device_id" "挂载完成态回读失败，已回滚" "" 1
		else
			kpanel_disk_management_reply rollback-failed "$device_id" "挂载完成态回读失败且回滚失败" "" 4
		fi
		return $?
	fi
	if [ "$persist" = 1 ]; then
		kpanel_disk_management_fstab_transaction ensure "$KPANEL_DISK_MANAGEMENT_PERSISTENCE_SOURCE" \
			"$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_FSTYPE"
		fstab_rc=$?
		backup="$KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP"
		if [ "$fstab_rc" -ne 0 ]; then
			if ! kpanel_disk_management_rollback_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$created" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX" ||
				[ "$KPANEL_DISK_MANAGEMENT_FSTAB_ROLLBACK_FAILED" = true ]; then
				kpanel_disk_management_reply rollback-failed "$device_id" "fstab 持久化失败且回滚未完整完成" "$backup" 4
			elif [ "$fstab_rc" -eq 2 ]; then
				kpanel_disk_management_reply needs-attention "$device_id" "fstab 存在冲突，实时挂载已回滚" "$backup" 3
			else
				kpanel_disk_management_reply failed "$device_id" "fstab 持久化失败，实时挂载已回滚" "$backup" 1
			fi
			return $?
		fi
	fi
	backup="${KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP:-}"
	kpanel_disk_management_reply applied "$device_id" "设备已挂载并完成状态回读" "$backup" 0
}

kpanel_disk_management_unmount_action() {
	local device_id="$1" mountpoint_hex="$2" remove_persistence="$3"
	local rc target mounted_rc source_rc fstab_rc backup=""
	if ! kpanel_disk_management_decode_mountpoint "$mountpoint_hex"; then
		kpanel_disk_management_reply failed "$device_id" "挂载点编码、规范路径或保护路径校验失败" "" 2
		return $?
	fi
	if ! kpanel_disk_management_mountpoint_parent_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
		kpanel_disk_management_reply needs-attention "$device_id" "卸载目标路径包含符号链接、非 root 目录或可被非 root 写入" "" 3
		return $?
	fi
	kpanel_disk_management_prepare_device "$device_id"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	target="$(kpanel_disk_management_target_device "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT")"
	rc=$?
	if [ "$rc" -eq 1 ]; then
		kpanel_disk_management_device_is_mounted "$device_id"
		mounted_rc=$?
		if [ "$mounted_rc" -eq 0 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "设备挂载在其他目标，拒绝卸载" "" 3
		elif [ "$mounted_rc" -eq 1 ]; then
			kpanel_disk_management_reply unchanged "$device_id" "设备未挂载在指定目标" "" 0
		else
			kpanel_disk_management_reply failed "$device_id" "无法可靠读取设备挂载状态" "" 1
		fi
		return $?
	elif [ "$rc" -ne 0 ]; then
		kpanel_disk_management_reply failed "$device_id" "无法可靠读取目标挂载状态" "" 1
		return $?
	fi
	[ "$target" = "$device_id" ] || {
		kpanel_disk_management_reply needs-attention "$device_id" "指定目标由其他设备占用" "" 3
		return $?
	}
	if [ "$remove_persistence" = 1 ]; then
		kpanel_disk_management_persistence_source "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH"
		source_rc=$?
		if [ "$source_rc" -ne 0 ]; then
			if [ "$source_rc" -eq 2 ]; then
				kpanel_disk_management_reply needs-attention "$device_id" "设备缺少 UUID/PARTUUID，无法精确移除持久化记录" "" 3
			else
				kpanel_disk_management_reply failed "$device_id" "无法读取设备持久化标识" "" 1
			fi
			return $?
		fi
	fi
	if ! kpanel_disk_management_mountpoint_parent_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
		kpanel_disk_management_reply needs-attention "$device_id" "卸载前安全复核失败" "" 3
		return $?
	fi
	if ! umount -- "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" >&2; then
		kpanel_disk_management_reply needs-attention "$device_id" "普通卸载失败，设备可能正被使用" "" 3
		return $?
	fi
	target="$(kpanel_disk_management_target_device "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT")"
	rc=$?
	if [ "$rc" -ne 1 ]; then
		kpanel_disk_management_reply failed "$device_id" "卸载完成态回读失败" "" 1
		return $?
	fi
	if ! kpanel_disk_management_mountpoint_path_secure "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" false; then
		if kpanel_disk_management_restore_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT"; then
			kpanel_disk_management_reply failed "$device_id" "卸载后安全属性复核失败，实时挂载已恢复" "" 1
		else
			kpanel_disk_management_reply rollback-failed "$device_id" "卸载后安全属性复核失败且实时挂载恢复失败" "" 4
		fi
		return $?
	fi
	if [ "$remove_persistence" = 1 ]; then
		kpanel_disk_management_fstab_transaction remove "$KPANEL_DISK_MANAGEMENT_PERSISTENCE_SOURCE" \
			"$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_FSTYPE"
		fstab_rc=$?
		backup="$KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP"
		if [ "$fstab_rc" -ne 0 ]; then
			if ! kpanel_disk_management_restore_live_mount "$device_id" "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" ||
				[ "$KPANEL_DISK_MANAGEMENT_FSTAB_ROLLBACK_FAILED" = true ]; then
				kpanel_disk_management_reply rollback-failed "$device_id" "持久化移除失败且实时挂载回滚失败" "$backup" 4
			elif [ "$fstab_rc" -eq 2 ]; then
				kpanel_disk_management_reply needs-attention "$device_id" "fstab 存在冲突，实时挂载已恢复" "$backup" 3
			else
				kpanel_disk_management_reply failed "$device_id" "持久化移除失败，实时挂载已恢复" "$backup" 1
			fi
			return $?
		fi
	fi
	kpanel_disk_management_forget_mountpoint "$device_id" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT" "$KPANEL_DISK_MANAGEMENT_MOUNTPOINT_HEX"
	backup="${KPANEL_DISK_MANAGEMENT_FSTAB_BACKUP:-}"
	kpanel_disk_management_reply applied "$device_id" "设备已从指定目标卸载" "$backup" 0
}

kpanel_disk_management_format_action() {
	local device_id="$1" requested_fstype="$2" command_name rc actual
	kpanel_disk_management_prepare_device "$device_id"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	kpanel_disk_management_require_safe_leaf
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	case "$requested_fstype" in
		ext4) command_name=mkfs.ext4 ;;
		xfs) command_name=mkfs.xfs ;;
		ntfs)
			if kpanel_disk_management_command_available mkfs.ntfs; then
				command_name=mkfs.ntfs
			elif kpanel_disk_management_command_available mkntfs; then
				command_name=mkntfs
			else
				command_name=""
			fi
			;;
		vfat)
			if kpanel_disk_management_command_available mkfs.vfat; then
				command_name=mkfs.vfat
			elif kpanel_disk_management_command_available mkfs.fat; then
				command_name=mkfs.fat
			else
				command_name=""
			fi
			;;
	esac
	if [ -z "$command_name" ] || ! kpanel_disk_management_command_available "$command_name"; then
		kpanel_disk_management_reply needs-attention "$device_id" "缺少所选文件系统的格式化工具" "" 3
		return $?
	fi
	case "$requested_fstype" in
		ext4) mkfs.ext4 -F "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		xfs) mkfs.xfs -f "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		ntfs)
			case "$command_name" in
				mkfs.ntfs) mkfs.ntfs -F "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
				mkntfs) mkntfs -F "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
			esac
			;;
		vfat)
			case "$command_name" in
				mkfs.vfat) mkfs.vfat "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
				mkfs.fat) mkfs.fat "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
			esac
			;;
	esac
	rc=$?
	if [ "$rc" -ne 0 ]; then
		kpanel_disk_management_reply failed "$device_id" "格式化命令失败，未声明可回滚" "" 1
		return $?
	fi
	command -v udevadm >/dev/null 2>&1 && udevadm settle >&2 || true
	actual="$(kpanel_disk_management_probe_fstype "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH")" || {
		kpanel_disk_management_reply failed "$device_id" "格式化后无法重读文件系统类型" "" 1
		return $?
	}
	[ "$actual" = "$requested_fstype" ] || {
		kpanel_disk_management_reply failed "$device_id" "格式化后文件系统类型回读不一致" "" 1
		return $?
	}
	kpanel_disk_management_reply applied "$device_id" "格式化已完成并通过文件系统类型回读" "" 0
}

kpanel_disk_management_check_action() {
	local device_id="$1" mode="$2" fstype command_name rc
	kpanel_disk_management_prepare_device "$device_id"
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	kpanel_disk_management_require_safe_leaf
	rc=$?
	if [ "$rc" -ne 0 ]; then
		if [ "$rc" -eq 3 ]; then
			kpanel_disk_management_reply needs-attention "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 3
		else
			kpanel_disk_management_reply failed "$device_id" "$KPANEL_DISK_MANAGEMENT_PREPARE_MESSAGE" "" 1
		fi
		return $?
	fi
	fstype="$(kpanel_disk_management_probe_fstype "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH")" || {
		kpanel_disk_management_reply needs-attention "$device_id" "无法识别可检查的文件系统" "" 3
		return $?
	}
	case "$fstype" in
		ext4) command_name=e2fsck ;;
		xfs) command_name=xfs_repair ;;
		ntfs) command_name=ntfsfix ;;
		vfat)
			if kpanel_disk_management_command_available fsck.vfat; then
				command_name=fsck.vfat
			elif kpanel_disk_management_command_available fsck.fat; then
				command_name=fsck.fat
			else
				command_name=""
			fi
			;;
		*)
			kpanel_disk_management_reply needs-attention "$device_id" "当前文件系统不在 v1 检查支持范围" "" 3
			return $?
			;;
	esac
	if [ -z "$command_name" ] || ! kpanel_disk_management_command_available "$command_name"; then
		kpanel_disk_management_reply needs-attention "$device_id" "缺少当前文件系统的检查工具" "" 3
		return $?
	fi
	case "$fstype:$mode" in
		ext4:readonly) e2fsck -fn "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		ext4:repair) e2fsck -fy "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		xfs:readonly) xfs_repair -n "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		xfs:repair) xfs_repair "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		ntfs:readonly) ntfsfix -n "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		ntfs:repair) ntfsfix "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
		vfat:readonly)
			case "$command_name" in
				fsck.vfat) fsck.vfat -n "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
				fsck.fat) fsck.fat -n "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
			esac
			;;
		vfat:repair)
			case "$command_name" in
				fsck.vfat) fsck.vfat -a "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
				fsck.fat) fsck.fat -a "$KPANEL_DISK_MANAGEMENT_DEVICE_PATH" >&2 ;;
			esac
			;;
	esac
	rc=$?
	if [ "$mode" = readonly ]; then
		if [ "$rc" -eq 0 ]; then
			kpanel_disk_management_reply unchanged "$device_id" "只读文件系统检查完成，未执行修复" "" 0
		else
			kpanel_disk_management_reply needs-attention "$device_id" "只读检查发现问题或检查工具未能完整执行" "" 3
		fi
		return $?
	fi
	case "$fstype:$rc" in
		ext4:0|ext4:1|ext4:2|ext4:3|vfat:0|vfat:1|xfs:0|ntfs:0)
			kpanel_disk_management_reply applied "$device_id" "文件系统修复命令已成功完成" "" 0
			;;
		*)
			kpanel_disk_management_reply failed "$device_id" "文件系统修复命令失败" "" 1
			;;
	esac
}

kpanel_disk_management_run_locked() (
	local action="$1"
	shift
	case "$action" in
		mount) kpanel_disk_management_mount_action "$@" ;;
		unmount) kpanel_disk_management_unmount_action "$@" ;;
		format) kpanel_disk_management_format_action "$@" ;;
		check) kpanel_disk_management_check_action "$@" ;;
		*) kpanel_disk_management_reply failed "" "不支持的 disk-management 动作" "" 2 ;;
	esac
)

kpanel_disk_management_dispatch() {
	local action="${1:-}" device_id="" lock_file rc
	shift || true
	[[ "${1:-}" =~ ^[0-9]+:[0-9]+$ ]] && device_id="$1"
	printf 'KPANEL_DISK_MANAGEMENT_PROTOCOL %s\n' "$KPANEL_DISK_MANAGEMENT_PROTOCOL_VERSION"
	kpanel_disk_management_require_platform
	rc=$?
	if [ "$rc" -ne 0 ]; then
		kpanel_disk_management_reply failed "" "$KPANEL_DISK_MANAGEMENT_REQUIRE_MESSAGE" "" "$rc"
		return $?
	fi
	case "$action" in
		mount|unmount)
			[ "$#" -eq 3 ] && [[ "$1" =~ ^[0-9]+:[0-9]+$ ]] &&
				[[ "$2" =~ ^[0-9a-fA-F]+$ ]] && [ "$(( ${#2} % 2 ))" -eq 0 ] &&
				[[ "$3" =~ ^[01]$ ]] || {
				kpanel_disk_management_reply failed "$device_id" "mount/unmount 参数无效" "" 2
				return $?
			}
			;;
		format)
			[ "$#" -eq 2 ] && [[ "$1" =~ ^[0-9]+:[0-9]+$ ]] && [[ "$2" =~ ^(ext4|xfs|ntfs|vfat)$ ]] || {
				kpanel_disk_management_reply failed "$device_id" "format 参数无效" "" 2
				return $?
			}
			;;
		check)
			[ "$#" -eq 2 ] && [[ "$1" =~ ^[0-9]+:[0-9]+$ ]] && [[ "$2" =~ ^(readonly|repair)$ ]] || {
				kpanel_disk_management_reply failed "$device_id" "check 参数无效" "" 2
				return $?
			}
			;;
		*)
			kpanel_disk_management_reply failed "$device_id" "用法: k kpanel disk-management <mount|unmount|format|check> ..." "" 2
			return $?
			;;
	esac
	lock_file="$(kpanel_disk_management_prepare_lock_file)" || {
		kpanel_disk_management_reply failed "$device_id" "disk-management 锁路径不安全或无法创建" "" 1
		return $?
	}
	exec 9<>"$lock_file" || {
		kpanel_disk_management_reply failed "$device_id" "无法打开 disk-management 锁" "" 1
		return $?
	}
	kpanel_disk_management_lock_file_secure "$lock_file" || {
		exec 9>&-
		kpanel_disk_management_reply failed "$device_id" "disk-management 锁文件打开后验证失败" "" 1
		return $?
	}
	if ! flock -w 5 -x 9 >/dev/null 2>&1; then
		exec 9>&-
		kpanel_disk_management_reply conflict "$device_id" "disk-management 写锁等待超时" "" 2
		return $?
	fi
	kpanel_disk_management_run_locked "$action" "$@"
}
