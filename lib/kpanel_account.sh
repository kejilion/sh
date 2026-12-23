#!/bin/bash
# kejilion.sh module: kpanel_account
kj_require kpanel_common || return 1

kpanel_account_error() {
	printf '%s\n' "$*" >&2
}

kpanel_account_emit() {
	local status="$1" version="${2:-}" backup="${3:-}"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_STATUS=%s\n' "$status"
	[ -z "$version" ] || printf 'KPANEL_ACCOUNT_MANAGEMENT_VERSION=%s\n' "$version"
	[ -z "$backup" ] || printf 'KPANEL_ACCOUNT_MANAGEMENT_BACKUP=%s\n' "$backup"
}

kpanel_account_root_path() {
	local path="$1"
	printf '%s%s\n' "${KPANEL_ACCOUNT_TEST_ROOT:-}" "$path"
}

kpanel_account_passwd_file() { kpanel_account_root_path /etc/passwd; }

kpanel_account_group_file() { kpanel_account_root_path /etc/group; }

kpanel_account_shadow_file() { kpanel_account_root_path /etc/shadow; }

kpanel_account_gshadow_file() { kpanel_account_root_path /etc/gshadow; }

kpanel_account_login_defs_file() { kpanel_account_root_path /etc/login.defs; }

kpanel_account_sudoers_file() { kpanel_account_root_path /etc/sudoers; }

kpanel_account_sudoers_dir() { kpanel_account_root_path /etc/sudoers.d; }

kpanel_account_sshd_config() { kpanel_account_root_path /etc/ssh/sshd_config; }

kpanel_account_sshd_fragment() { kpanel_account_root_path /etc/ssh/sshd_config.d/00-kejilion-account-management.conf; }

kpanel_account_host_path() {
	local path="$1"
	if [ -n "${KPANEL_ACCOUNT_TEST_ROOT:-}" ]; then
		printf '%s%s\n' "$KPANEL_ACCOUNT_TEST_ROOT" "$path"
	else
		printf '%s\n' "$path"
	fi
}

kpanel_account_valid_username() {
	[[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && [[ "$1" != *'$' ]]
}

kpanel_account_require() {
	local write="$1" command
	shift
	[ "${KJ_ACCOUNT_MANAGEMENT_NONINTERACTIVE:-}" = "1" ] || {
		kpanel_account_error "KPanel account-management 协议环境未启用"
		return 2
	}
	[ "$EUID" -eq 0 ] || {
		kpanel_account_error "KPanel account-management 协议必须以 root 运行"
		return 1
	}
	[ "$(uname -s 2>/dev/null)" = Linux ] || {
		kpanel_account_error "KPanel account-management 协议仅支持 Linux"
		return 2
	}
	for command in "$@"; do
		command -v "$command" >/dev/null 2>&1 || {
			kpanel_account_error "缺少 account-management 依赖: $command"
			return 2
		}
	done
	if [ "$write" = true ]; then
		for command in flock cp mv chmod chown mktemp; do
			command -v "$command" >/dev/null 2>&1 || {
				kpanel_account_error "缺少 account-management 写入依赖: $command"
				return 2
			}
		done
	fi
}

kpanel_account_file_safe() {
	local path="$1" max_bytes="$2" max_lines="$3"
	[ -f "$path" ] && [ ! -L "$path" ] || return 1
	kpanel_system_resource_file_within_bounds "$path" "$max_bytes" "$max_lines"
}

kpanel_account_find_record() {
	local username="$1" passwd_file
	passwd_file="$(kpanel_account_passwd_file)"
	awk -F: -v username="$username" '$1 == username { print; found=1; exit } END { exit(found ? 0 : 1) }' "$passwd_file"
}

kpanel_account_exists() {
	kpanel_account_find_record "$1" >/dev/null 2>&1
}

kpanel_account_home() {
	local record
	record="$(kpanel_account_find_record "$1")" || return 1
	printf '%s\n' "$record" | awk -F: '{print $6}'
}

kpanel_account_authorized_keys() {
	local username="$1" home
	home="$(kpanel_account_home "$username")" || return 1
	[[ "$home" = /* ]] && [ "$home" != / ] || return 1
	printf '%s/.ssh/authorized_keys\n' "$(kpanel_account_host_path "$home")"
}

kpanel_account_capture_keys() {
	local username="$1" target="$2" path
	path="$(kpanel_account_authorized_keys "$username")" || return 1
	: > "$target" || return 1
	[ ! -e "$path" ] && return 0
	[ -f "$path" ] && [ ! -L "$path" ] || return 1
	if [ -n "${KPANEL_ACCOUNT_TEST_ROOT:-}" ]; then
		cat -- "$path" > "$target" || return 1
	else
		runuser -u "$username" -- cat -- "$path" > "$target" 2>/dev/null || return 1
	fi
	kpanel_system_resource_file_within_bounds "$target" 131072 128
}

kpanel_account_key_valid() {
	local key="$1" temporary LC_ALL=C
	[ -n "$key" ] && [ "${#key}" -le 4096 ] && [[ "$key" != *$'\n'* ]] && [[ "$key" != *$'\r'* ]] || return 1
	case "$key" in
		ssh-rsa\ *|ssh-ed25519\ *|ecdsa-sha2-*\ *|sk-ssh-ed25519@openssh.com\ *|sk-ecdsa-sha2-nistp256@openssh.com\ *) ;;
		*) return 1 ;;
	esac
	temporary="$(mktemp /tmp/kejilion-account-key.XXXXXX)" || return 1
	chmod 600 "$temporary" || { rm -f -- "$temporary"; return 1; }
	printf '%s\n' "$key" > "$temporary" || { rm -f -- "$temporary"; return 1; }
	ssh-keygen -lf "$temporary" >/dev/null 2>&1
	local result=$?
	rm -f -- "$temporary"
	return "$result"
}

kpanel_account_key_id() {
	printf '%s' "$1" | sha256sum | awk '{print $1}'
}

kpanel_account_install_keys() {
	local username="$1" desired="$2" path ssh_dir temp uid gid
	path="$(kpanel_account_authorized_keys "$username")" || return 1
	ssh_dir="$(dirname -- "$path")" || return 1
	[ ! -L "$ssh_dir" ] && [ ! -L "$path" ] || return 1
	uid="$(kpanel_account_find_record "$username" | awk -F: '{print $3}')" || return 1
	gid="$(kpanel_account_find_record "$username" | awk -F: '{print $4}')" || return 1
	if [ -n "${KPANEL_ACCOUNT_TEST_ROOT:-}" ]; then
		mkdir -p -- "$ssh_dir" || return 1
		chmod 700 "$ssh_dir" || return 1
		temp="$(mktemp "$ssh_dir/.authorized_keys.XXXXXX")" || return 1
		cp -- "$desired" "$temp" && chmod 600 "$temp" && mv -f -- "$temp" "$path" || { rm -f -- "$temp"; return 1; }
		return 0
	fi
	runuser -u "$username" -- mkdir -p -- "$ssh_dir" >/dev/null 2>&1 || return 1
	runuser -u "$username" -- chmod 700 "$ssh_dir" >/dev/null 2>&1 || return 1
	temp="$ssh_dir/.authorized_keys.kpanel.$$.$RANDOM"
	runuser -u "$username" -- tee "$temp" < "$desired" >/dev/null 2>&1 || return 1
	if ! runuser -u "$username" -- chmod 600 "$temp" >/dev/null 2>&1 ||
		! runuser -u "$username" -- mv -f -- "$temp" "$path" >/dev/null 2>&1; then
		runuser -u "$username" -- rm -f -- "$temp" >/dev/null 2>&1 || true
		return 1
	fi
	chown "$uid:$gid" "$ssh_dir" "$path" >/dev/null 2>&1 || return 1
}

kpanel_account_password_status() {
	local username="$1" status
	status="$(passwd -S "$username" 2>/dev/null | awk '{print $2}')" || return 1
	case "$status" in
		P) printf '%s\n' enabled ;;
		L|LK) printf '%s\n' locked ;;
		NP) printf '%s\n' unset ;;
		*) printf '%s\n' unknown ;;
	esac
}

kpanel_account_admin_group() {
	if getent group sudo >/dev/null 2>&1; then
		printf '%s\n' sudo
	elif getent group wheel >/dev/null 2>&1; then
		printf '%s\n' wheel
	else
		return 1
	fi
}

kpanel_account_sudo_file() {
	printf '%s/90-kejilion-%s\n' "$(kpanel_account_sudoers_dir)" "$1"
}

kpanel_account_role() {
	local username="$1" groups sudo_file
	[ "$username" = root ] && { printf '%s\n' root; return 0; }
	sudo_file="$(kpanel_account_sudo_file "$username")"
	if [ -f "$sudo_file" ] && [ ! -L "$sudo_file" ] &&
		grep -Fqx "$username ALL=(ALL:ALL) NOPASSWD:ALL" "$sudo_file"; then
		printf '%s\n' passwordless-admin
		return 0
	fi
	groups="$(id -nG "$username" 2>/dev/null)" || return 1
	case " $groups " in
		*' sudo '*|*' wheel '*) printf '%s\n' administrator ;;
		*) printf '%s\n' standard ;;
	esac
}

kpanel_account_sshd_effective() {
	local config password pubkey root
	config="$(kpanel_account_sshd_config)"
	[ -f "$config" ] && [ ! -L "$config" ] || return 1
	while read -r key value _; do
		case "$key" in
			passwordauthentication) password="$value" ;;
			pubkeyauthentication) pubkey="$value" ;;
			permitrootlogin) root="$value" ;;
		esac
	done < <(sshd -T -f "$config" 2>/dev/null)
	[ "$password" = yes ] || password=no
	[ "$pubkey" = yes ] || pubkey=no
	case "$root" in
		yes) root=enabled ;;
		prohibit-password|without-password) root=key-only ;;
		no) root=disabled ;;
		*) root=custom ;;
	esac
	printf '%s %s %s\n' "$password" "$pubkey" "$root"
}

kpanel_account_version() {
	local canonical file username auth sudo_file effective version
	canonical="$(mktemp /tmp/kejilion-account-version.XXXXXX)" || return 1
	chmod 600 "$canonical" || { rm -f -- "$canonical"; return 1; }
	for file in "$(kpanel_account_passwd_file)" "$(kpanel_account_group_file)" \
		"$(kpanel_account_shadow_file)" "$(kpanel_account_gshadow_file)" \
		"$(kpanel_account_sudoers_file)" "$(kpanel_account_sshd_config)" "$(kpanel_account_sshd_fragment)"; do
		if [ -e "$file" ]; then
			kpanel_account_file_safe "$file" 1048576 8192 || { rm -f -- "$canonical"; return 1; }
			printf 'file=%s ' "$file" >> "$canonical"
			sha256sum -- "$file" >> "$canonical" || { rm -f -- "$canonical"; return 1; }
		else
			printf 'file=%s absent\n' "$file" >> "$canonical"
		fi
	done
	effective="$(kpanel_account_sshd_effective)" || { rm -f -- "$canonical"; return 1; }
	printf 'sshd=%s\n' "$effective" >> "$canonical"
	while IFS=: read -r username _; do
		kpanel_account_valid_username "$username" || continue
		auth="$(mktemp /tmp/kejilion-account-auth.XXXXXX)" || { rm -f -- "$canonical"; return 1; }
		if kpanel_account_capture_keys "$username" "$auth"; then
			printf 'keys=%s ' "$username" >> "$canonical"
			sha256sum -- "$auth" | awk '{print $1}' >> "$canonical" || { rm -f -- "$canonical" "$auth"; return 1; }
		else
			printf 'keys=%s unreadable\n' "$username" >> "$canonical"
		fi
		rm -f -- "$auth"
		sudo_file="$(kpanel_account_sudo_file "$username")"
		if [ -e "$sudo_file" ]; then
			kpanel_account_file_safe "$sudo_file" 4096 16 || { rm -f -- "$canonical"; return 1; }
			printf 'sudo=%s ' "$username" >> "$canonical"
			sha256sum -- "$sudo_file" >> "$canonical" || { rm -f -- "$canonical"; return 1; }
		fi
	done < "$(kpanel_account_passwd_file)"
	version="$(sha256sum -- "$canonical" | awk '{print $1}')"
	rm -f -- "$canonical"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || return 1
	printf '%s\n' "$version"
}

kpanel_account_hex() {
	printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'
}

kpanel_account_status() {
	local version effective password_auth pubkey_auth root_login passwd_file login_defs uid_min=1000
	local username _ uid gid gecos home shell groups password role kind account_record auth key key_id key_type fingerprint comment
	local total=0 emitted=0 truncated=false key_count key_temp
	kpanel_account_require false awk cat getent grep id mktemp od passwd runuser sha256sum ssh-keygen sshd stat tr wc || return $?
	[ "$#" -eq 0 ] || { kpanel_account_error "status 不接受额外参数"; kpanel_account_emit failed; return 2; }
	passwd_file="$(kpanel_account_passwd_file)"
	kpanel_account_file_safe "$passwd_file" 1048576 8192 || { kpanel_account_emit failed; return 1; }
	login_defs="$(kpanel_account_login_defs_file)"
	if [ -f "$login_defs" ] && [ ! -L "$login_defs" ]; then
		uid_min="$(awk '$1 == "UID_MIN" && $2 ~ /^[0-9]+$/ {print $2; exit}' "$login_defs")"
		[[ "$uid_min" =~ ^[0-9]+$ ]] || uid_min=1000
	fi
	version="$(kpanel_account_version)" || { kpanel_account_error "无法计算账户资源版本"; kpanel_account_emit failed; return 1; }
	effective="$(kpanel_account_sshd_effective)" || { kpanel_account_emit failed "$version"; return 1; }
	read -r password_auth pubkey_auth root_login <<< "$effective"
	while IFS=: read -r username _; do
		kpanel_account_valid_username "$username" || continue
		total=$((total + 1))
	done < "$passwd_file"
	[ "$total" -le 256 ] || truncated=true
	kpanel_account_emit ok "$version"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_PASSWORD_AUTH=%s\n' "$password_auth"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_PUBKEY_AUTH=%s\n' "$pubkey_auth"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_ROOT_LOGIN=%s\n' "$root_login"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_TOTAL=%s\n' "$total"
	printf 'KPANEL_ACCOUNT_MANAGEMENT_TRUNCATED=%s\n' "$truncated"
	while IFS=: read -r username _ uid gid gecos home shell; do
		[ "$emitted" -lt 256 ] || break
		kpanel_account_valid_username "$username" || continue
		groups="$(id -nG "$username" 2>/dev/null | tr ' ' ',')" || groups=""
		password="$(kpanel_account_password_status "$username")" || password=unknown
		role="$(kpanel_account_role "$username")" || role=standard
		if [ "$username" = root ]; then kind=root; elif [ "$uid" -ge "$uid_min" ] 2>/dev/null; then kind=human; else kind=system; fi
		key_temp="$(mktemp /tmp/kejilion-account-status-keys.XXXXXX)" || { kpanel_account_emit failed "$version"; return 1; }
		key_count=0
		if kpanel_account_capture_keys "$username" "$key_temp"; then
			while IFS= read -r key || [ -n "$key" ]; do
				[ -n "$key" ] || continue
				kpanel_account_key_valid "$key" || continue
				[ "$key_count" -lt 32 ] || break
				key_id="$(kpanel_account_key_id "$key")"
				key_type="${key%% *}"
				fingerprint="$(printf '%s\n' "$key" | ssh-keygen -lf /dev/stdin 2>/dev/null | awk '{print $2}')"
				comment="$(printf '%s\n' "$key" | awk '{ $1=""; $2=""; sub(/^  */, ""); print }' | tr '\t\r\n' '   ' | cut -c1-128)"
				printf 'KPANEL_ACCOUNT_MANAGEMENT_KEY_HEX=%s\n' "$(kpanel_account_hex "$username	$key_id	$key_type	$fingerprint	$comment")"
				key_count=$((key_count + 1))
			done < "$key_temp"
		fi
		rm -f -- "$key_temp"
		account_record="$username	$uid	$gid	$home	$shell	$kind	$password	$role	$groups	$key_count"
		printf 'KPANEL_ACCOUNT_MANAGEMENT_ACCOUNT_HEX=%s\n' "$(kpanel_account_hex "$account_record")"
		emitted=$((emitted + 1))
	done < "$passwd_file"
}

kpanel_account_read_secret() {
	local maximum="$1" frame bytes line_feeds
	KPANEL_ACCOUNT_SECRET=""
	frame="$(mktemp /tmp/kejilion-account-secret.XXXXXX)" || return 1
	chmod 600 "$frame" || { rm -f -- "$frame"; return 1; }
	head -c "$((maximum + 2))" > "$frame" 2>/dev/null || { rm -f -- "$frame"; return 1; }
	bytes="$(wc -c < "$frame")" || { rm -f -- "$frame"; return 1; }
	if [ "$bytes" -lt 2 ] || [ "$bytes" -gt "$((maximum + 1))" ] ||
		! LC_ALL=C tr -d '\000' < "$frame" | cmp -s - "$frame" || LC_ALL=C grep -q $'\r' "$frame"; then
		rm -f -- "$frame"; return 1
	fi
	line_feeds="$(LC_ALL=C tr -cd '\n' < "$frame" | wc -c)" || { rm -f -- "$frame"; return 1; }
	[ "$line_feeds" -eq 1 ] && [ "$(tail -c 1 "$frame" | wc -l)" -eq 1 ] || { rm -f -- "$frame"; return 1; }
	IFS= read -r KPANEL_ACCOUNT_SECRET < "$frame" || { rm -f -- "$frame"; return 1; }
	rm -f -- "$frame"
}

kpanel_account_snapshot_core() {
	local snapshot="$1" file name
	for name in passwd group shadow gshadow; do
		case "$name" in
			passwd) file="$(kpanel_account_passwd_file)" ;;
			group) file="$(kpanel_account_group_file)" ;;
			shadow) file="$(kpanel_account_shadow_file)" ;;
			gshadow) file="$(kpanel_account_gshadow_file)" ;;
		esac
		[ ! -e "$file" ] || cp -p -- "$file" "$snapshot/$name" || return 1
	done
}

kpanel_account_restore_core() {
	local snapshot="$1" file name
	for name in passwd group shadow gshadow; do
		[ -f "$snapshot/$name" ] || continue
		case "$name" in
			passwd) file="$(kpanel_account_passwd_file)" ;;
			group) file="$(kpanel_account_group_file)" ;;
			shadow) file="$(kpanel_account_shadow_file)" ;;
			gshadow) file="$(kpanel_account_gshadow_file)" ;;
		esac
		cp -p -- "$snapshot/$name" "$file" || return 1
	done
}

kpanel_account_snapshot_ssh() {
	local snapshot="$1" main fragment
	main="$(kpanel_account_sshd_config)"; fragment="$(kpanel_account_sshd_fragment)"
	[ ! -e "$main" ] || cp -p -- "$main" "$snapshot/sshd_config" || return 1
	if [ -e "$fragment" ]; then cp -p -- "$fragment" "$snapshot/sshd_fragment" || return 1; else : > "$snapshot/sshd_fragment.absent"; fi
}

kpanel_account_reload_ssh() {
	if command -v systemctl >/dev/null 2>&1; then
		systemctl reload sshd >/dev/null 2>&1 || systemctl reload ssh >/dev/null 2>&1
	elif command -v service >/dev/null 2>&1; then
		service sshd reload >/dev/null 2>&1 || service ssh reload >/dev/null 2>&1
	else
		return 1
	fi
}

kpanel_account_restore_ssh() {
	local snapshot="$1" main fragment
	main="$(kpanel_account_sshd_config)"; fragment="$(kpanel_account_sshd_fragment)"
	[ ! -f "$snapshot/sshd_config" ] || cp -p -- "$snapshot/sshd_config" "$main" || return 1
	if [ -f "$snapshot/sshd_fragment.absent" ]; then rm -f -- "$fragment" || return 1; else cp -p -- "$snapshot/sshd_fragment" "$fragment" || return 1; fi
	sshd -t -f "$main" >/dev/null 2>&1 && kpanel_account_reload_ssh
}

kpanel_account_apply_ssh_policy() {
	local password_auth="$1" root_login="$2" main fragment main_temp fragment_temp
	main="$(kpanel_account_sshd_config)"; fragment="$(kpanel_account_sshd_fragment)"
	[ -f "$main" ] && [ ! -L "$main" ] && [ ! -L "$fragment" ] || return 1
	mkdir -p -- "$(dirname -- "$fragment")" || return 1
	fragment_temp="$(mktemp "$(dirname -- "$fragment")/.00-kejilion-account-management.conf.XXXXXX")" || return 1
	{
		printf '%s\n' '# Managed by kejilion.sh account-management protocol v1'
		printf 'PubkeyAuthentication yes\n'
		[ "$password_auth" = enabled ] && printf 'PasswordAuthentication yes\n' || printf 'PasswordAuthentication no\n'
		printf 'KbdInteractiveAuthentication no\nChallengeResponseAuthentication no\nUsePAM yes\n'
		case "$root_login" in enabled) printf 'PermitRootLogin yes\n' ;; key-only) printf 'PermitRootLogin prohibit-password\n' ;; disabled) printf 'PermitRootLogin no\n' ;; *) rm -f -- "$fragment_temp"; return 1 ;; esac
	} > "$fragment_temp" || { rm -f -- "$fragment_temp"; return 1; }
	chmod 600 "$fragment_temp" && chown 0:0 "$fragment_temp" || { rm -f -- "$fragment_temp"; return 1; }
	main_temp="$(mktemp "$(dirname -- "$main")/.sshd_config.XXXXXX")" || { rm -f -- "$fragment_temp"; return 1; }
	awk '
		BEGIN { inserted=0 }
		/^[[:space:]]*Include[[:space:]]+\/etc\/ssh\/sshd_config\.d\/\*\.conf([[:space:]]|$)/ { if (!inserted) { print "Include /etc/ssh/sshd_config.d/*.conf"; inserted=1 }; next }
		{ if (!inserted && $0 !~ /^[[:space:]]*(#|$)/) { print "Include /etc/ssh/sshd_config.d/*.conf"; inserted=1 }; print }
		END { if (!inserted) print "Include /etc/ssh/sshd_config.d/*.conf" }
	' "$main" > "$main_temp" || { rm -f -- "$fragment_temp" "$main_temp"; return 1; }
	chmod --reference="$main" "$main_temp" 2>/dev/null || chmod 600 "$main_temp"
	chown --reference="$main" "$main_temp" 2>/dev/null || chown 0:0 "$main_temp"
	mv -f -- "$fragment_temp" "$fragment" && mv -f -- "$main_temp" "$main" || { rm -f -- "$fragment_temp" "$main_temp"; return 1; }
	sshd -t -f "$main" >/dev/null 2>&1 && kpanel_account_reload_ssh
}

kpanel_account_set_role() {
	local username="$1" role="$2" admin_group sudo_file sudo_dir groups
	[ "$username" != root ] || return 1
	sudo_file="$(kpanel_account_sudo_file "$username")"; sudo_dir="$(dirname -- "$sudo_file")"
	[ ! -L "$sudo_dir" ] && [ ! -L "$sudo_file" ] || return 1
	mkdir -p -- "$sudo_dir" || return 1
	case "$role" in
		standard)
			gpasswd -d "$username" sudo >/dev/null 2>&1 || true
			gpasswd -d "$username" wheel >/dev/null 2>&1 || true
			rm -f -- "$sudo_file" || return 1
			;;
		administrator)
			admin_group="$(kpanel_account_admin_group)" || return 1
			[ "$(kpanel_account_password_status "$username")" = enabled ] || return 2
			usermod -a -G "$admin_group" "$username" || return 1
			rm -f -- "$sudo_file" || return 1
			;;
		passwordless-admin)
			admin_group="$(kpanel_account_admin_group)" || return 1
			usermod -a -G "$admin_group" "$username" || return 1
			printf '%s ALL=(ALL:ALL) NOPASSWD:ALL\n' "$username" > "$sudo_file" || return 1
			chmod 440 "$sudo_file" && chown 0:0 "$sudo_file" || return 1
			visudo -cf "$sudo_file" >/dev/null 2>&1 || return 1
			;;
		*) return 2 ;;
	esac
	[ "$(kpanel_account_role "$username")" = "$role" ]
}

kpanel_account_create() {
	local username="$1" role="$2" credential="$3" secret="$4"
	local desired sudo_file LC_ALL=C
	kpanel_account_valid_username "$username" && [ "$username" != root ] && ! kpanel_account_exists "$username" || return 2
	case "$role" in standard|administrator|passwordless-admin) ;; *) return 2 ;; esac
	case "$credential" in
		password) [ "${#secret}" -ge 8 ] && [ "${#secret}" -le 256 ] || return 2 ;;
		key) kpanel_account_key_valid "$secret" || return 2; [ "$role" != administrator ] || return 2 ;;
		*) return 2 ;;
	esac
	useradd -m -s /bin/bash "$username" || return 1
	if [ "$credential" = password ]; then
		if ! printf '%s:%s\n' "$username" "$secret" | chpasswd; then
			userdel -r "$username" >/dev/null 2>&1 || true
			return 1
		fi
	else
		desired="$(mktemp /tmp/kejilion-account-create-key.XXXXXX)" || {
			userdel -r "$username" >/dev/null 2>&1 || true
			return 1
		}
		printf '%s\n' "$secret" > "$desired"
		if ! kpanel_account_install_keys "$username" "$desired"; then
			rm -f -- "$desired"
			userdel -r "$username" >/dev/null 2>&1 || true
			return 1
		fi
		rm -f -- "$desired"
		if ! passwd -l "$username" >/dev/null 2>&1; then
			userdel -r "$username" >/dev/null 2>&1 || true
			return 1
		fi
	fi
	if ! kpanel_account_set_role "$username" "$role"; then
		sudo_file="$(kpanel_account_sudo_file "$username")"
		rm -f -- "$sudo_file" >/dev/null 2>&1 || true
		userdel -r "$username" >/dev/null 2>&1 || true
		return 1
	fi
}

kpanel_account_write_failure() {
	local snapshot="$1" original_version="$2" message="$3" restore_core="${4:-false}" restore_ssh="${5:-false}"
	local version recovery restore_ok=true
	kpanel_account_error "$message"
	[ "$restore_core" != true ] || kpanel_account_restore_core "$snapshot" || restore_ok=false
	[ "$restore_ssh" != true ] || kpanel_account_restore_ssh "$snapshot" || restore_ok=false
	version="$(kpanel_account_version 2>/dev/null || true)"
	if [ "$restore_ok" = true ] && [ "$version" = "$original_version" ]; then
		rm -rf -- "$snapshot"
		kpanel_account_emit failed "$version"
		return 1
	fi
	if recovery="$(kpanel_system_resource_persist_recovery_snapshot "$snapshot" account-management)"; then
		kpanel_account_emit rollback-failed "$version" "$recovery"
	else
		kpanel_account_emit rollback-failed "$version"
	fi
	return 1
}

kpanel_account_action() {
	local action="$1" expected="$2" current snapshot final recovery username role credential marker secret="" changed=true
	local LC_ALL=C
	shift 2
	kpanel_system_resource_valid_version "$expected" || { kpanel_account_emit failed; return 2; }
	current="$(kpanel_account_version)" || { kpanel_account_emit failed; return 1; }
	if [ "$current" != "$expected" ]; then kpanel_account_emit conflict "$current"; return 2; fi
	snapshot="$(kpanel_system_resource_tempdir account-management)" || { kpanel_account_emit failed "$current"; return 1; }
	case "$action" in
		create)
			[ "$#" -eq 4 ] && [ "$4" = --secret-stdin ] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; role="$2"; credential="$3"
			[ "$credential" = password ] && marker=256 || marker=4096
			kpanel_account_read_secret "$marker" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			secret="$KPANEL_ACCOUNT_SECRET"
			kpanel_account_snapshot_core "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if ! kpanel_account_create "$username" "$role" "$credential" "$secret"; then kpanel_account_write_failure "$snapshot" "$current" "创建账户失败，已尝试恢复账户数据库" true false; return $?; fi
			;;
		set-password)
			[ "$#" -eq 2 ] && [ "$2" = --secret-stdin ] && kpanel_account_exists "$1" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; kpanel_account_read_secret 256 || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			[ "${#KPANEL_ACCOUNT_SECRET}" -ge 8 ] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			kpanel_account_snapshot_core "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if ! printf '%s:%s\n' "$username" "$KPANEL_ACCOUNT_SECRET" | chpasswd; then kpanel_account_write_failure "$snapshot" "$current" "修改密码失败，已尝试恢复" true false; return $?; fi
			;;
		add-key)
			[ "$#" -eq 2 ] && [ "$2" = --secret-stdin ] && kpanel_account_exists "$1" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; kpanel_account_read_secret 4096 || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }; secret="$KPANEL_ACCOUNT_SECRET"
			kpanel_account_key_valid "$secret" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			local keys desired
			keys="$snapshot/authorized_keys"; desired="$snapshot/authorized_keys.desired"
			kpanel_account_capture_keys "$username" "$keys" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if grep -Fqx "$secret" "$keys"; then rm -rf -- "$snapshot"; kpanel_account_emit unchanged "$current"; return 0; fi
			cp -- "$keys" "$desired" && printf '%s\n' "$secret" >> "$desired" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if ! kpanel_account_install_keys "$username" "$desired"; then
				kpanel_account_install_keys "$username" "$keys" >/dev/null 2>&1 || true
				kpanel_account_write_failure "$snapshot" "$current" "添加 SSH 公钥失败，已尝试恢复" false false
				return $?
			fi
			;;
		delete-key)
			[ "$#" -eq 2 ] && kpanel_account_exists "$1" && [[ "$2" =~ ^[0-9a-f]{64}$ ]] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; local key_id="$2" keys="$snapshot/authorized_keys" desired="$snapshot/authorized_keys.desired" line found=false
			kpanel_account_capture_keys "$username" "$keys" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			: > "$desired"
			while IFS= read -r line || [ -n "$line" ]; do if [ -n "$line" ] && [ "$(kpanel_account_key_id "$line")" = "$key_id" ]; then found=true; else printf '%s\n' "$line" >> "$desired"; fi; done < "$keys"
			if [ "$found" = false ]; then rm -rf -- "$snapshot"; kpanel_account_emit unchanged "$current"; return 0; fi
			if ! kpanel_account_install_keys "$username" "$desired"; then
				kpanel_account_install_keys "$username" "$keys" >/dev/null 2>&1 || true
				kpanel_account_write_failure "$snapshot" "$current" "删除 SSH 公钥失败，已尝试恢复" false false
				return $?
			fi
			;;
		set-role)
			[ "$#" -eq 2 ] && kpanel_account_exists "$1" && [ "$1" != root ] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; role="$2"; [ "$(kpanel_account_role "$username")" != "$role" ] || { rm -rf -- "$snapshot"; kpanel_account_emit unchanged "$current"; return 0; }
			kpanel_account_snapshot_core "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			local sudo_file; sudo_file="$(kpanel_account_sudo_file "$username")"; if [ -e "$sudo_file" ]; then cp -p -- "$sudo_file" "$snapshot/sudo" || { rm -rf -- "$snapshot"; return 1; }; else : > "$snapshot/sudo.absent"; fi
			if ! kpanel_account_set_role "$username" "$role"; then
				if [ -f "$snapshot/sudo.absent" ]; then rm -f -- "$sudo_file" >/dev/null 2>&1 || true; else cp -p -- "$snapshot/sudo" "$sudo_file" >/dev/null 2>&1 || true; fi
				kpanel_account_write_failure "$snapshot" "$current" "调整账户角色失败，已尝试恢复" true false
				return $?
			fi
			;;
		set-ssh-policy)
			[ "$#" -eq 2 ] && [[ "$1" =~ ^(enabled|disabled)$ ]] && [[ "$2" =~ ^(enabled|key-only|disabled)$ ]] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			kpanel_account_snapshot_ssh "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if ! kpanel_account_apply_ssh_policy "$1" "$2"; then kpanel_account_write_failure "$snapshot" "$current" "SSH 登录策略应用失败，已尝试恢复" false true; return $?; fi
			;;
		disable-root)
			[ "$#" -eq 0 ] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			if [ "$(kpanel_account_password_status root)" = locked ] && [ "$(kpanel_account_sshd_effective | awk '{print $3}')" = disabled ]; then rm -rf -- "$snapshot"; kpanel_account_emit unchanged "$current"; return 0; fi
			kpanel_account_snapshot_core "$snapshot" && kpanel_account_snapshot_ssh "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if ! passwd -l root >/dev/null 2>&1 || ! kpanel_account_apply_ssh_policy "$(kpanel_account_sshd_effective | awk '{print $1 == "yes" ? "enabled" : "disabled"}')" disabled; then kpanel_account_write_failure "$snapshot" "$current" "禁用 Root 失败，已尝试恢复" true true; return $?; fi
			;;
		create-admin-disable-root)
			[ "$#" -eq 3 ] && [ "$3" = --secret-stdin ] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; credential="$2"; [ "$credential" = password ] && marker=256 || marker=4096
			kpanel_account_read_secret "$marker" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }; secret="$KPANEL_ACCOUNT_SECRET"
			kpanel_account_snapshot_core "$snapshot" && kpanel_account_snapshot_ssh "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			role=administrator; [ "$credential" = key ] && role=passwordless-admin
			if ! kpanel_account_create "$username" "$role" "$credential" "$secret"; then
				kpanel_account_write_failure "$snapshot" "$current" "替代管理员创建失败，已尝试恢复" true true
				return $?
			fi
			if ! passwd -l root >/dev/null 2>&1 ||
				! kpanel_account_apply_ssh_policy "$([ "$credential" = password ] && printf enabled || printf disabled)" disabled; then
				rm -f -- "$(kpanel_account_sudo_file "$username")" >/dev/null 2>&1 || true
				userdel -r "$username" >/dev/null 2>&1 || true
				kpanel_account_write_failure "$snapshot" "$current" "Root 安全迁移失败，已尝试恢复" true true
				return $?
			fi
			;;
		delete)
			[ "$#" -eq 2 ] && kpanel_account_valid_username "$1" && [ "$1" != root ] && [[ "$2" =~ ^(true|false)$ ]] || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2; }
			username="$1"; if ! kpanel_account_exists "$username"; then rm -rf -- "$snapshot"; kpanel_account_emit unchanged "$current"; return 0; fi
			local sudo_file; sudo_file="$(kpanel_account_sudo_file "$username")"
			kpanel_account_snapshot_core "$snapshot" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }
			if [ -e "$sudo_file" ]; then cp -p -- "$sudo_file" "$snapshot/sudo" || { rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 1; }; else : > "$snapshot/sudo.absent"; fi
			if ! { if [ "$2" = true ]; then userdel -r "$username"; else userdel "$username"; fi; }; then
				if [ "$2" = false ]; then
					kpanel_account_write_failure "$snapshot" "$current" "删除账户失败，已尝试恢复账户数据库" true false
					return $?
				fi
				kpanel_account_restore_core "$snapshot" >/dev/null 2>&1 || true
				final="$(kpanel_account_version 2>/dev/null || true)"
				recovery="$(kpanel_system_resource_persist_recovery_snapshot "$snapshot" account-management 2>/dev/null || true)"
				kpanel_account_error "删除账户及主目录失败，主目录可能已被部分删除，需要人工检查"
				kpanel_account_emit needs-attention "$final" "$recovery"
				return 1
			fi
			rm -f -- "$sudo_file" || { rm -rf -- "$snapshot"; kpanel_account_emit needs-attention "$(kpanel_account_version 2>/dev/null || true)"; return 1; }
			;;
		*) rm -rf -- "$snapshot"; kpanel_account_emit failed "$current"; return 2 ;;
	esac
	final="$(kpanel_account_version)" || { rm -rf -- "$snapshot"; kpanel_account_emit needs-attention; return 1; }
	[ "$final" != "$current" ] || changed=false
	rm -rf -- "$snapshot"
	[ "$changed" = true ] && kpanel_account_emit applied "$final" || kpanel_account_emit unchanged "$final"
}

kpanel_account_run_locked() (
	local action="$1" expected="$2" lock_file
	shift 2
	lock_file="$(kpanel_system_resource_prepare_lock_file)" || { kpanel_account_emit failed; return 1; }
	exec 9<>"$lock_file" || { kpanel_account_emit failed; return 1; }
	kpanel_system_resource_lock_path_secure "$lock_file" file 600 || { kpanel_account_emit failed; return 1; }
	if ! flock -w 5 -x 9 >/dev/null 2>&1; then kpanel_account_emit conflict "$(kpanel_account_version 2>/dev/null || true)"; return 2; fi
	kpanel_account_action "$action" "$expected" "$@"
)

kpanel_account_dispatch() {
	local action="${1:-}"
	[ "$#" -ge 1 ] || { kpanel_account_emit failed; return 2; }
	shift
	case "$action" in
		status) kpanel_account_status "$@" ;;
		create|set-password|add-key|delete-key|set-role|set-ssh-policy|disable-root|create-admin-disable-root|delete)
			[ "$#" -ge 1 ] || { kpanel_account_emit failed; return 2; }
			local expected="$1"; shift
			kpanel_account_require true awk cat chpasswd cmp cut getent gpasswd grep head id mkdir mktemp od passwd runuser sed sha256sum ssh-keygen sshd stat tail tr useradd userdel usermod visudo wc || { kpanel_account_emit failed; return $?; }
			kpanel_account_run_locked "$action" "$expected" "$@"
			;;
		*) kpanel_account_error "不支持的 account-management 动作"; kpanel_account_emit failed; return 2 ;;
	esac
}
