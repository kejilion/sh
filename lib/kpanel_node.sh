#!/bin/bash
# kejilion.sh module: kpanel_node

kpanel_node_paths() {
	KPANEL_NODE_HOME="/usr/local/lib/kejilion-node"
	KPANEL_NODE_BINARY="${KPANEL_NODE_HOME}/kejilion-node"
	KPANEL_NODE_UPDATER="${KPANEL_NODE_HOME}/update.sh"
	KPANEL_NODE_FILE_SERVICE="kejilion-node-file.service"
	KPANEL_NODE_SYSTEMD_DIR="/etc/systemd/system"
	KPANEL_NODE_OPENRC_DIR="/etc/init.d"
	KPANEL_NODE_UPDATE_PERIODIC="/etc/periodic/hourly/kejilion-node-update"
	KPANEL_NODE_UPDATE_CRON="${KPANEL_NODE_HOME}/update-cron.sh"
	KPANEL_NODE_CRONTAB="/etc/crontabs/root"
	KPANEL_NODE_SSH_LOGIN_SERVICE="${KPANEL_NODE_SYSTEMD_DIR}/kejilion-node-ssh-login.service"
	KPANEL_NODE_SSH_LOGIN_RUNTIME="/run/kejilion-node-ssh"
	KPANEL_NODE_SSH_LOGIN_EVENT="${KPANEL_NODE_SSH_LOGIN_RUNTIME}/ssh-login.json"
	KPANEL_NODE_CONFIG_DIR="/etc/kejilion-node"
	KPANEL_NODE_CONFIG="${KPANEL_NODE_CONFIG_DIR}/node.json"
	KPANEL_NODE_TERMINAL_CONFIG="${KPANEL_NODE_CONFIG_DIR}/terminal.json"
	KPANEL_NODE_ENROLLMENT_FINGERPRINT="${KPANEL_NODE_CONFIG_DIR}/enrollment-token.sha256"
	KPANEL_NODE_ENROLLMENT_STAGE="${KPANEL_NODE_CONFIG_DIR}/.enrollment-stage"
	KPANEL_NODE_SYSTEMCTL="$(type -P systemctl 2>/dev/null || true)"
	KPANEL_NODE_RC_SERVICE="$(type -P rc-service 2>/dev/null || true)"
	KPANEL_NODE_RC_UPDATE="$(type -P rc-update 2>/dev/null || true)"
	KPANEL_NODE_SUPERVISE_DAEMON="$(type -P supervise-daemon 2>/dev/null || true)"
	KPANEL_NODE_INIT_SYSTEM=""
}

kpanel_node_detect_init_system() {
	source <(kpanel_node_procd_helpers_template)
	if [ "$(cat /proc/1/comm 2>/dev/null)" = procd ]; then
		kpanel_node_procd_capable || { echo "procd 依赖缺失或不可信：需要 rc.common、procd.sh、ubus、jsonfilter 和可用的 service 总线。" >&2; return 1; }
		KPANEL_NODE_INIT_SYSTEM=procd
		KPANEL_NODE_SSH_LOGIN_SERVICE="${KPANEL_NODE_OPENRC_DIR}/kejilion-node-ssh-login"
		return 0
	fi
	if [ -d /run/systemd/system ] && [ -n "$KPANEL_NODE_SYSTEMCTL" ] && [ -x "$KPANEL_NODE_SYSTEMCTL" ]; then
		KPANEL_NODE_INIT_SYSTEM=systemd
		KPANEL_NODE_SSH_LOGIN_SERVICE="${KPANEL_NODE_SYSTEMD_DIR}/kejilion-node-ssh-login.service"
		return 0
	fi
	if [ -d /run/openrc ] && [ -n "$KPANEL_NODE_RC_SERVICE" ] && [ -x "$KPANEL_NODE_RC_SERVICE" ] &&
		[ -n "$KPANEL_NODE_RC_UPDATE" ] && [ -x "$KPANEL_NODE_RC_UPDATE" ] &&
		[ -n "$KPANEL_NODE_SUPERVISE_DAEMON" ] && [ -x "$KPANEL_NODE_SUPERVISE_DAEMON" ] &&
		command -v logger >/dev/null 2>&1; then
		KPANEL_NODE_INIT_SYSTEM=openrc
		KPANEL_NODE_SSH_LOGIN_SERVICE="${KPANEL_NODE_OPENRC_DIR}/kejilion-node-ssh-login"
		return 0
	fi
	echo "当前系统需要运行 systemd、OpenRC 或原生 procd（需可信的 rc.common/procd.sh、ubus、jsonfilter），无法安装 KPanel 轻量节点。" >&2
	return 1
}

kpanel_node_service_name() {
	case "$KPANEL_NODE_INIT_SYSTEM" in
		openrc|procd) printf '%s\n' "${1%.service}" ;;
		*) printf '%s\n' "$1" ;;
	esac
}

kpanel_node_service_exists() {
	local service
	service="$(kpanel_node_service_name "$1")" || return 1
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) "$KPANEL_NODE_SYSTEMCTL" cat "$service" >/dev/null 2>&1 ;;
		openrc) [ -f "${KPANEL_NODE_OPENRC_DIR}/${service}" ] && [ ! -L "${KPANEL_NODE_OPENRC_DIR}/${service}" ] && [ -x "${KPANEL_NODE_OPENRC_DIR}/${service}" ] ;;
		procd) [ -x "${KPANEL_NODE_OPENRC_DIR}/${service}" ] && kpanel_node_procd_trusted_path "${KPANEL_NODE_OPENRC_DIR}/${service}" ;;
		*) return 1 ;;
	esac
}

kpanel_node_service_action() {
	local action="$1" service pid
	service="$(kpanel_node_service_name "$2")" || return 1
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) "$KPANEL_NODE_SYSTEMCTL" "$action" "$service" ;;
		openrc)
			case "$action" in
				enable) "$KPANEL_NODE_RC_UPDATE" add "$service" default ;;
				disable) "$KPANEL_NODE_RC_UPDATE" del "$service" default ;;
				start|stop|restart|status) "$KPANEL_NODE_RC_SERVICE" "$service" "$action" ;;
				is-active) "$KPANEL_NODE_RC_SERVICE" "$service" status >/dev/null 2>&1 ;;
				*) return 2 ;;
			esac
			;;
		procd)
			kpanel_node_service_exists "$service" || return 1
			case "$action" in
				is-active)
					if [ "$service" = cron ]; then
						ubus -t 5 call service list '{"name":"cron"}' | jsonfilter -e "@.cron.instances.*.running" | grep -qx true
					else
						pid="$(kpanel_node_procd_pid "$service")" && [ "/proc/${pid}/exe" -ef "$KPANEL_NODE_BINARY" ]
					fi
					;;
				status)
					if kpanel_node_service_action is-active "$service"; then
						printf '%s: running\n' "$service"
					else
						printf '%s: inactive or unavailable\n' "$service"; return 3
					fi
					;;
				enable|disable|start|stop|restart) "${KPANEL_NODE_OPENRC_DIR}/${service}" "$action" ;;
				*) return 2 ;;
			esac
			;;
		*) return 1 ;;
	esac
}

kpanel_node_service_reload_manager() {
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) "$KPANEL_NODE_SYSTEMCTL" daemon-reload ;;
		openrc|procd) return 0 ;;
		*) return 1 ;;
	esac
}

kpanel_node_procd_cron_line() {
	printf '%s\n' '17 * * * * /usr/local/lib/kejilion-node/update-cron.sh # KPanel lightweight node updater'
}

kpanel_node_procd_cron_write() {
	local action="$1" directory="${KPANEL_NODE_CRONTAB%/*}" temporary line
	line="$(kpanel_node_procd_cron_line)"
	if [ "$action" = remove ] && [ ! -e "$KPANEL_NODE_CRONTAB" ] && [ ! -L "$KPANEL_NODE_CRONTAB" ]; then return 0; fi
	if [ ! -e "$directory" ] && [ ! -L "$directory" ]; then mkdir -m 0700 "$directory" || return 1; fi
	[ -d "$directory" ] && kpanel_node_procd_trusted_path "$directory" || return 1
	if [ -e "$KPANEL_NODE_CRONTAB" ] || [ -L "$KPANEL_NODE_CRONTAB" ]; then
		[ -f "$KPANEL_NODE_CRONTAB" ] && kpanel_node_procd_trusted_path "$KPANEL_NODE_CRONTAB" &&
			[ "$(stat -c '%h' "$KPANEL_NODE_CRONTAB")" = 1 ] || return 1
	fi
	if [ "$action" = remove ] && ! grep -Fxq "$line" "$KPANEL_NODE_CRONTAB"; then return 0; fi
	temporary="$(mktemp "${directory}/.kejilion-node-cron.XXXXXX")" || return 1
	if [ -f "$KPANEL_NODE_CRONTAB" ]; then
		awk -v managed="$line" '$0 != managed { print }' "$KPANEL_NODE_CRONTAB" >"$temporary" || { rm -f -- "$temporary"; return 1; }
	fi
	if [ "$action" = add ]; then printf '%s\n' "$line" >>"$temporary" || { rm -f -- "$temporary"; return 1; }; fi
	# BusyBox crond reloads changed crontab directories at its next minute tick.
	# Atomic replacement preserves every unrelated job and never stops shared cron.
	if ! chown root:root "$temporary" || ! chmod 0600 "$temporary" || ! mv -f -- "$temporary" "$KPANEL_NODE_CRONTAB"; then
		rm -f -- "$temporary"; return 1
	fi
}

kpanel_node_update_schedule_enable() {
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) kpanel_node_service_action enable kejilion-node-update.timer ;;
		openrc)
			[ -f "$KPANEL_NODE_UPDATE_PERIODIC" ] && [ ! -L "$KPANEL_NODE_UPDATE_PERIODIC" ] && [ -x "$KPANEL_NODE_UPDATE_PERIODIC" ] || return 1
			kpanel_node_service_action enable crond
			;;
		procd)
			[ -x "$KPANEL_NODE_UPDATE_CRON" ] && kpanel_node_procd_trusted_path "$KPANEL_NODE_UPDATE_CRON" || return 1
			kpanel_node_procd_cron_write add && kpanel_node_service_action enable cron
			;;
		*) return 1 ;;
	esac
}

kpanel_node_update_schedule_start() {
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) kpanel_node_service_action start kejilion-node-update.timer ;;
		openrc)
			kpanel_node_service_action is-active crond || kpanel_node_service_action start crond
			;;
		procd) kpanel_node_service_action is-active cron || kpanel_node_service_action start cron ;;
		*) return 1 ;;
	esac
}

kpanel_node_update_schedule_stop() {
	[ "$KPANEL_NODE_INIT_SYSTEM" != systemd ] || kpanel_node_service_action stop kejilion-node-update.timer
}

kpanel_node_update_schedule_disable() {
	case "$KPANEL_NODE_INIT_SYSTEM" in
		systemd) kpanel_node_service_action disable kejilion-node-update.timer ;;
		procd) kpanel_node_procd_cron_write remove ;;
	esac
}

kpanel_node_require_platform() {
	[ "$(id -u)" = "0" ] || {
		echo "KPanel 轻量节点安装需要 root 权限。" >&2
		return 1
	}
	[ "$(uname -s)" = Linux ] || { echo "KPanel 轻量节点仅支持 Linux。" >&2; return 1; }
	case "$(uname -m)" in
		x86_64|amd64) KPANEL_NODE_ARCH=amd64 ;;
		aarch64|arm64) KPANEL_NODE_ARCH=arm64 ;;
		*) echo "当前 CPU 架构暂不支持 KPanel 轻量节点（支持 amd64/x86_64、arm64/aarch64）。" >&2; return 1 ;;
	esac
}

kpanel_node_dependency_init_hint() {
	local pid1=""
	IFS= read -r pid1 </proc/1/comm || true
	KPANEL_NODE_DEPENDENCY_INIT=""
	if [ "$pid1" = procd ]; then
		[ -f /etc/rc.common ] && [ -f /lib/functions/procd.sh ] && [ -x /etc/init.d/cron ] || {
			echo "procd 基础服务不完整，无法自动安装轻量节点依赖。" >&2; return 1
		}
		KPANEL_NODE_DEPENDENCY_INIT=procd
	elif [ -d /run/systemd/system ] && [ -n "$KPANEL_NODE_SYSTEMCTL" ] && [ -x "$KPANEL_NODE_SYSTEMCTL" ]; then
		KPANEL_NODE_DEPENDENCY_INIT=systemd
	elif [ -d /run/openrc ] && [ -n "$KPANEL_NODE_RC_SERVICE" ] && [ -x "$KPANEL_NODE_RC_SERVICE" ] &&
		[ -n "$KPANEL_NODE_RC_UPDATE" ] && [ -x "$KPANEL_NODE_RC_UPDATE" ] &&
		[ -n "$KPANEL_NODE_SUPERVISE_DAEMON" ] && [ -x "$KPANEL_NODE_SUPERVISE_DAEMON" ]; then
		[ -x /etc/init.d/crond ] && [ -d /etc/periodic/hourly ] || {
			echo "OpenRC 缺少 crond 服务或 /etc/periodic/hourly，无法自动安装轻量节点依赖。" >&2; return 1
		}
		KPANEL_NODE_DEPENDENCY_INIT=openrc
	else
		echo "当前系统需要运行 systemd、OpenRC 或原生 procd，无法自动安装轻量节点依赖。" >&2
		return 1
	fi
}

kpanel_node_account_tool_available() {
	type -P useradd >/dev/null 2>&1 || type -P systemd-sysusers >/dev/null 2>&1 || {
		type -P adduser >/dev/null 2>&1 && type -P addgroup >/dev/null 2>&1
	}
}

kpanel_node_collect_missing_dependencies() {
	local command_name
	KPANEL_NODE_MISSING_DEPENDENCIES=()
	local -a commands=(bash curl sha256sum mktemp flock stat readlink awk grep sed cmp od tr install)
	case "${KPANEL_NODE_DEPENDENCY_INIT:-}" in
		procd) commands+=(ubus jsonfilter logread) ;;
		openrc) commands+=(logger) ;;
	esac
	for command_name in "${commands[@]}"; do
		type -P "$command_name" >/dev/null 2>&1 || KPANEL_NODE_MISSING_DEPENDENCIES+=("$command_name")
	done
	kpanel_node_account_tool_available || KPANEL_NODE_MISSING_DEPENDENCIES+=(account-tools)
}

kpanel_node_report_missing_dependencies() {
	echo "仍缺少轻量节点依赖: ${KPANEL_NODE_MISSING_DEPENDENCIES[*]}。请按系统软件源提示处理后重试。" >&2
}

kpanel_node_dependency_family() {
	local release=/etc/os-release key value os_id="" os_like="" family
	local -a families=()
	[ -r "$release" ] || release=/usr/lib/os-release
	# os-release is data, never shell code. No source/eval or external parser is
	# used here because grep/awk/sed themselves may be missing.
	if [ -r "$release" ]; then
		while IFS='=' read -r key value; do
			case "$key" in ID|ID_LIKE) ;; *) continue ;; esac
			case "$value" in \"*\") value="${value:1:${#value}-2}" ;; \'*\') value="${value:1:${#value}-2}" ;; esac
			[[ "$value" =~ ^[a-z0-9._\ -]*$ ]] || continue
			case "$key" in ID) os_id="$value" ;; ID_LIKE) os_like="$value" ;; esac
		done <"$release"
	fi
	# Native procd plus OpenWrt metadata also covers derivatives with their own
	# ID. apk on OpenWrt still uses OpenWrt's split package names, not Alpine's.
	if [ "$KPANEL_NODE_DEPENDENCY_INIT" = procd ] && [ -f /etc/openwrt_release ]; then
		KPANEL_NODE_DEPENDENCY_FAMILY=openwrt; return 0
	fi
	read -r -a families <<<"$os_id $os_like"
	for family in "${families[@]}"; do
		case "$family" in
			openwrt) KPANEL_NODE_DEPENDENCY_FAMILY=openwrt; return 0 ;;
			alpine) KPANEL_NODE_DEPENDENCY_FAMILY=alpine; return 0 ;;
			debian|ubuntu) KPANEL_NODE_DEPENDENCY_FAMILY=debian; return 0 ;;
			fedora|rhel|centos|rocky|almalinux|ol|amzn) KPANEL_NODE_DEPENDENCY_FAMILY=rpm; return 0 ;;
		esac
	done
	echo "无法识别原生软件包家族，未自动安装依赖。" >&2
	return 1
}

kpanel_node_native_package_manager() {
	local name="$1" directory
	# Never pick an Entware /opt binary or a user-supplied PATH wrapper.
	for directory in /usr/bin /bin /usr/sbin /sbin; do
		if [ -f "${directory}/${name}" ] && [ -x "${directory}/${name}" ]; then
			printf '%s\n' "${directory}/${name}"; return 0
		fi
	done
	return 1
}

kpanel_node_dependency_package() {
	local dependency="$1"
	case "$dependency" in
		bash|curl|grep|sed) printf '%s\n' "$dependency" ;;
		awk) printf '%s\n' gawk ;;
		cmp) printf '%s\n' diffutils ;;
		install|od|stat|sha256sum|mktemp|readlink|tr)
			if [ "$KPANEL_NODE_DEPENDENCY_FAMILY" = openwrt ]; then printf 'coreutils-%s\n' "$dependency"; else printf '%s\n' coreutils; fi ;;
		flock)
			case "$KPANEL_NODE_DEPENDENCY_FAMILY" in openwrt|alpine) printf '%s\n' flock ;; *) printf '%s\n' util-linux ;; esac ;;
		logger)
			case "$KPANEL_NODE_DEPENDENCY_FAMILY" in alpine) printf '%s\n' logger ;; debian) printf '%s\n' bsdutils ;; rpm) printf '%s\n' util-linux ;; *) return 1 ;; esac ;;
		account-tools)
			case "$KPANEL_NODE_DEPENDENCY_FAMILY" in
				openwrt) printf '%s\n' shadow-useradd ;; alpine) printf '%s\n' shadow ;;
				debian) printf '%s\n' passwd ;; rpm) printf '%s\n' shadow-utils ;;
			esac ;;
		ubus|jsonfilter|logread)
			[ "$KPANEL_NODE_DEPENDENCY_FAMILY" = openwrt ] || return 1
			if [ "$dependency" = logread ]; then printf '%s\n' logd; else printf '%s\n' "$dependency"; fi ;;
		*) return 1 ;;
	esac
}

kpanel_node_ensure_dependencies() {
	local manager="" alternate="" manager_name="" dependency package found existing
	local -a packages=()
	kpanel_node_require_platform || return 1
	kpanel_node_dependency_init_hint || return 1
	kpanel_node_collect_missing_dependencies
	[ "${#KPANEL_NODE_MISSING_DEPENDENCIES[@]}" -gt 0 ] || return 0
	if ! kpanel_node_dependency_family; then kpanel_node_report_missing_dependencies; return 1; fi
	case "$KPANEL_NODE_DEPENDENCY_FAMILY" in
		openwrt)
			manager="$(kpanel_node_native_package_manager opkg || true)"
			alternate="$(kpanel_node_native_package_manager apk || true)"
			if [ -n "$manager" ] && [ -n "$alternate" ]; then
				echo "同时发现原生 opkg 和 apk，无法安全确定软件包管理器；请手动补齐依赖。" >&2
				kpanel_node_report_missing_dependencies; return 1
			fi
			if [ -n "$manager" ]; then manager_name=opkg; else manager="$alternate"; manager_name=apk; fi ;;
		alpine) manager_name=apk; manager="$(kpanel_node_native_package_manager apk || true)" ;;
		debian) manager_name=apt-get; manager="$(kpanel_node_native_package_manager apt-get || true)" ;;
		rpm)
			manager_name=dnf; manager="$(kpanel_node_native_package_manager dnf || true)"
			if [ -z "$manager" ]; then manager_name=yum; manager="$(kpanel_node_native_package_manager yum || true)"; fi ;;
	esac
	if [ -z "$manager" ]; then
		echo "未找到该系统的原生软件包管理器，未自动安装依赖。" >&2
		kpanel_node_report_missing_dependencies; return 1
	fi
	for dependency in "${KPANEL_NODE_MISSING_DEPENDENCIES[@]}"; do
		package="$(kpanel_node_dependency_package "$dependency")" || {
			echo "该系统没有可确认的依赖包映射: $dependency" >&2
			kpanel_node_report_missing_dependencies; return 1
		}
		found=false
		for existing in "${packages[@]}"; do [ "$existing" != "$package" ] || found=true; done
		[ "$found" = true ] || packages+=("$package")
	done
	echo "正在使用 ${manager_name} 补齐轻量节点依赖: ${packages[*]}"
	# One index refresh and one transaction; never change repositories, disable
	# signature checks, install an init system, or upgrade the whole system.
	local installed=false
	case "$manager_name" in
		opkg) "$manager" update && "$manager" install "${packages[@]}" && installed=true ;;
		apk) "$manager" update && "$manager" add "${packages[@]}" && installed=true ;;
		apt-get) "$manager" update && DEBIAN_FRONTEND=noninteractive "$manager" install -y --no-install-recommends "${packages[@]}" && installed=true ;;
		dnf|yum) "$manager" -y makecache && "$manager" -y install "${packages[@]}" && installed=true ;;
	esac
	hash -r
	kpanel_node_collect_missing_dependencies
	if [ "$installed" != true ]; then
		echo "轻量节点依赖安装失败；请检查上方软件包管理器的原始错误。" >&2
		[ "${#KPANEL_NODE_MISSING_DEPENDENCIES[@]}" -eq 0 ] || kpanel_node_report_missing_dependencies
		return 1
	fi
	[ "${#KPANEL_NODE_MISSING_DEPENDENCIES[@]}" -eq 0 ] || { kpanel_node_report_missing_dependencies; return 1; }
}

kpanel_node_preflight() {
	local command_name
	kpanel_node_require_platform || return 1
	for command_name in bash curl sha256sum mktemp flock stat readlink awk grep sed cmp od tr; do
		command -v "$command_name" >/dev/null 2>&1 || { echo "缺少必要命令: ${command_name}" >&2; return 1; }
	done
	kpanel_node_detect_init_system || return 1
	KPANEL_NODE_INSTALL_BIN="$(type -P install 2>/dev/null || true)"
	[ -n "$KPANEL_NODE_INSTALL_BIN" ] && [ -x "$KPANEL_NODE_INSTALL_BIN" ] || {
		echo "缺少必要命令: install (coreutils)" >&2
		return 1
	}
	if ! kpanel_node_account_tool_available; then
		echo "缺少系统账户创建工具: useradd、systemd-sysusers 或 adduser/addgroup" >&2
		return 1
	fi
	if [ "$KPANEL_NODE_INIT_SYSTEM" = openrc ]; then
		[ -d "$KPANEL_NODE_OPENRC_DIR" ] && [ -d "${KPANEL_NODE_UPDATE_PERIODIC%/*}" ] &&
			[ -x "${KPANEL_NODE_OPENRC_DIR}/crond" ] || {
			echo "OpenRC 系统缺少 crond 服务或 /etc/periodic/hourly，无法启用安全自动更新。" >&2
			return 1
		}
	fi
	if [ "$KPANEL_NODE_INIT_SYSTEM" = procd ]; then
		[ -x "${KPANEL_NODE_OPENRC_DIR}/cron" ] && kpanel_node_procd_trusted_path "${KPANEL_NODE_OPENRC_DIR}/cron" || {
			echo "procd 系统缺少可信的 /etc/init.d/cron，无法启用安全自动更新。" >&2
			return 1
		}
		for command_name in ubus jsonfilter logread; do
			command -v "$command_name" >/dev/null 2>&1 || { echo "缺少必要命令: ${command_name}" >&2; return 1; }
		done
	fi
}

kpanel_node_ensure_account() {
	local nologin_shell="/usr/sbin/nologin" sysusers_config=""
	if id kejilion-node >/dev/null 2>&1; then
		[ "$(id -gn kejilion-node 2>/dev/null)" = "kejilion-node" ] &&
			[ "$(id -u kejilion-node)" != 0 ] && [ "$(id -g kejilion-node)" != 0 ] || {
			echo "现有 kejilion-node 账户的主组不安全，拒绝继续。" >&2
			return 1
		}
		return 0
	fi
	[ -x "$nologin_shell" ] || nologin_shell="/sbin/nologin"
	[ -x "$nologin_shell" ] || nologin_shell="/bin/false"

	if command -v useradd >/dev/null 2>&1; then
		useradd --system --user-group --no-create-home --home-dir /nonexistent --shell "$nologin_shell" kejilion-node || return 1
	elif command -v systemd-sysusers >/dev/null 2>&1; then
		sysusers_config="$(mktemp /tmp/kejilion-node-sysusers.XXXXXX)" || return 1
		printf 'u kejilion-node - "KPanel Lightweight Monitoring Node" /nonexistent %s\n' "$nologin_shell" >"$sysusers_config"
		if ! systemd-sysusers "$sysusers_config"; then
			rm -f -- "$sysusers_config"
			return 1
		fi
		rm -f -- "$sysusers_config"
	elif adduser --help 2>&1 | grep -q -- '--system'; then
		adduser --system --group --no-create-home --home /nonexistent --shell "$nologin_shell" kejilion-node || return 1
	else
		command -v addgroup >/dev/null 2>&1 || {
			echo "缺少系统组创建工具: addgroup" >&2
			return 1
		}
		addgroup -S kejilion-node >/dev/null 2>&1 || true
		adduser -S -D -H -h /nonexistent -s "$nologin_shell" -G kejilion-node kejilion-node || return 1
	fi

	id kejilion-node >/dev/null 2>&1 && [ "$(id -gn kejilion-node 2>/dev/null)" = "kejilion-node" ] &&
		[ "$(id -u kejilion-node)" != 0 ] && [ "$(id -g kejilion-node)" != 0 ] || {
		echo "KPanel 轻量节点低权限账户创建失败。" >&2
		return 1
	}
}

kpanel_node_lock() {
	# Only source the fixed template above, never an installed/remote helper.
	source <(kpanel_node_lock_template)
	kpanel_node_acquire_lock
}

kpanel_node_stage_paths() {
	KPANEL_NODE_STAGE_TOKEN="${KPANEL_NODE_ENROLLMENT_STAGE}/token.sha256"
	KPANEL_NODE_STAGE_CONFIG="${KPANEL_NODE_ENROLLMENT_STAGE}/node.json"
	KPANEL_NODE_STAGE_CONFIG_SHA="${KPANEL_NODE_ENROLLMENT_STAGE}/node.sha256"
	KPANEL_NODE_STAGE_TERMINAL="${KPANEL_NODE_ENROLLMENT_STAGE}/terminal.json"
	KPANEL_NODE_STAGE_TERMINAL_STATE="${KPANEL_NODE_ENROLLMENT_STAGE}/terminal.state"
	KPANEL_NODE_STAGE_BATCH_ATTEMPT="${KPANEL_NODE_ENROLLMENT_STAGE}/batch-enrollment-attempt.json"
}

kpanel_node_safe_regular_file() {
	local path="$1"
	[ -f "$path" ] && [ ! -L "$path" ] && [ "$(stat -c '%u:%h' "$path")" = "0:1" ]
}

kpanel_node_validate_config_dir() {
	local gid
	gid="$(id -g kejilion-node)" || return 1
	[ -d "$KPANEL_NODE_CONFIG_DIR" ] && [ ! -L "$KPANEL_NODE_CONFIG_DIR" ] &&
		[ "$(stat -c '%u:%g:%a' "$KPANEL_NODE_CONFIG_DIR")" = "0:${gid}:750" ]
}

kpanel_node_read_fingerprint() {
	local path="$1" value
	[ -e "$path" ] || [ -L "$path" ] || return 1
	kpanel_node_safe_regular_file "$path" || return 1
	IFS= read -r value <"$path" || return 1
	[[ "$value" =~ ^[0-9a-f]{64}$ ]] || return 1
	printf '%s\n' "$value"
}

kpanel_node_clear_enrollment_stage() {
	local path
	kpanel_node_stage_paths
	[ -e "$KPANEL_NODE_ENROLLMENT_STAGE" ] || [ -L "$KPANEL_NODE_ENROLLMENT_STAGE" ] || return 0
	[ -d "$KPANEL_NODE_ENROLLMENT_STAGE" ] && [ ! -L "$KPANEL_NODE_ENROLLMENT_STAGE" ] &&
		[ "$(stat -c '%u:%a' "$KPANEL_NODE_ENROLLMENT_STAGE")" = "0:700" ] || return 1
	for path in "$KPANEL_NODE_STAGE_TOKEN" "$KPANEL_NODE_STAGE_CONFIG" "$KPANEL_NODE_STAGE_CONFIG_SHA" \
		"$KPANEL_NODE_STAGE_TERMINAL" "$KPANEL_NODE_STAGE_TERMINAL_STATE" "$KPANEL_NODE_STAGE_BATCH_ATTEMPT"; do
		[ -e "$path" ] || [ -L "$path" ] || continue
		kpanel_node_safe_regular_file "$path" || return 1
		rm -f -- "$path" || return 1
	done
	for path in "$KPANEL_NODE_ENROLLMENT_STAGE"/.node.json.tmp-* \
		"$KPANEL_NODE_ENROLLMENT_STAGE"/.terminal.json.tmp-* \
		"$KPANEL_NODE_ENROLLMENT_STAGE"/.batch-enrollment-attempt.tmp-*; do
		[ -e "$path" ] || [ -L "$path" ] || continue
		kpanel_node_safe_regular_file "$path" || return 1
		rm -f -- "$path" || return 1
	done
	rmdir -- "$KPANEL_NODE_ENROLLMENT_STAGE"
}

kpanel_node_prepare_stage_manifest() {
	local config_hash terminal_state=absent
	kpanel_node_stage_paths
	kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_CONFIG" && [ -s "$KPANEL_NODE_STAGE_CONFIG" ] || return 1
	for metadata in "$KPANEL_NODE_STAGE_CONFIG_SHA" "$KPANEL_NODE_STAGE_TERMINAL_STATE"; do
		[ -e "$metadata" ] || [ -L "$metadata" ] || continue
		kpanel_node_safe_regular_file "$metadata" || return 1
	done
	config_hash="$(sha256sum "$KPANEL_NODE_STAGE_CONFIG" | awk '{print $1}')"
	[[ "$config_hash" =~ ^[0-9a-f]{64}$ ]] || return 1
	printf '%s\n' "$config_hash" >"$KPANEL_NODE_STAGE_CONFIG_SHA" || return 1
	chmod 0600 "$KPANEL_NODE_STAGE_CONFIG_SHA" || return 1
	if [ -e "$KPANEL_NODE_STAGE_TERMINAL" ] || [ -L "$KPANEL_NODE_STAGE_TERMINAL" ]; then
		kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_TERMINAL" && [ -s "$KPANEL_NODE_STAGE_TERMINAL" ] || return 1
		terminal_state=present
	fi
	printf '%s\n' "$terminal_state" >"$KPANEL_NODE_STAGE_TERMINAL_STATE" || return 1
	chmod 0600 "$KPANEL_NODE_STAGE_TERMINAL_STATE"
}

kpanel_node_write_fingerprint() {
	local fingerprint="$1" pending="${KPANEL_NODE_CONFIG_DIR}/.enrollment-token.pending"
	if [ -e "$KPANEL_NODE_ENROLLMENT_FINGERPRINT" ] || [ -L "$KPANEL_NODE_ENROLLMENT_FINGERPRINT" ]; then
		kpanel_node_safe_regular_file "$KPANEL_NODE_ENROLLMENT_FINGERPRINT" || return 1
	fi
	if [ -e "$pending" ] || [ -L "$pending" ]; then
		kpanel_node_safe_regular_file "$pending" || return 1
		rm -f -- "$pending" || return 1
	fi
	(umask 077; set -C; printf '%s\n' "$fingerprint" >"$pending") || return 1
	chown root:root "$pending" || return 1
	chmod 0600 "$pending" || return 1
	mv -f -- "$pending" "$KPANEL_NODE_ENROLLMENT_FINGERPRINT"
}

kpanel_node_finalize_enrollment() {
	local fingerprint="$1" staged_fingerprint expected_hash actual_hash terminal_state
	kpanel_node_stage_paths
	staged_fingerprint="$(kpanel_node_read_fingerprint "$KPANEL_NODE_STAGE_TOKEN")" || return 1
	[ "$staged_fingerprint" = "$fingerprint" ] || return 1
	if [ -e "$KPANEL_NODE_STAGE_CONFIG" ] || [ -L "$KPANEL_NODE_STAGE_CONFIG" ]; then
		kpanel_node_prepare_stage_manifest || return 1
	elif ! kpanel_node_read_fingerprint "$KPANEL_NODE_STAGE_CONFIG_SHA" >/dev/null 2>&1 ||
		[ ! -e "$KPANEL_NODE_STAGE_TERMINAL_STATE" ]; then
		return 1
	fi
	expected_hash="$(kpanel_node_read_fingerprint "$KPANEL_NODE_STAGE_CONFIG_SHA")" || return 1
	if [ -e "$KPANEL_NODE_STAGE_CONFIG" ] || [ -L "$KPANEL_NODE_STAGE_CONFIG" ]; then
		kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_CONFIG" || return 1
		actual_hash="$(sha256sum "$KPANEL_NODE_STAGE_CONFIG" | awk '{print $1}')"
		[ "$actual_hash" = "$expected_hash" ] || return 1
		if [ -e "$KPANEL_NODE_CONFIG" ] || [ -L "$KPANEL_NODE_CONFIG" ]; then
			kpanel_node_safe_regular_file "$KPANEL_NODE_CONFIG" || return 1
		fi
		chown root:kejilion-node "$KPANEL_NODE_STAGE_CONFIG" || return 1
		chmod 0640 "$KPANEL_NODE_STAGE_CONFIG" || return 1
		mv -f -- "$KPANEL_NODE_STAGE_CONFIG" "$KPANEL_NODE_CONFIG" || return 1
	else
		kpanel_node_safe_regular_file "$KPANEL_NODE_CONFIG" || return 1
		actual_hash="$(sha256sum "$KPANEL_NODE_CONFIG" | awk '{print $1}')"
		[ "$actual_hash" = "$expected_hash" ] || return 1
	fi
	kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_TERMINAL_STATE" || return 1
	IFS= read -r terminal_state <"$KPANEL_NODE_STAGE_TERMINAL_STATE" || return 1
	case "$terminal_state" in
		present)
			if [ -e "$KPANEL_NODE_STAGE_TERMINAL" ] || [ -L "$KPANEL_NODE_STAGE_TERMINAL" ]; then
				kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_TERMINAL" || return 1
				if [ -e "$KPANEL_NODE_TERMINAL_CONFIG" ] || [ -L "$KPANEL_NODE_TERMINAL_CONFIG" ]; then
					kpanel_node_safe_regular_file "$KPANEL_NODE_TERMINAL_CONFIG" || return 1
				fi
				chown root:root "$KPANEL_NODE_STAGE_TERMINAL" || return 1
				chmod 0600 "$KPANEL_NODE_STAGE_TERMINAL" || return 1
				mv -f -- "$KPANEL_NODE_STAGE_TERMINAL" "$KPANEL_NODE_TERMINAL_CONFIG" || return 1
			else
				kpanel_node_safe_regular_file "$KPANEL_NODE_TERMINAL_CONFIG" || return 1
			fi
			;;
		absent)
			if [ -e "$KPANEL_NODE_TERMINAL_CONFIG" ] || [ -L "$KPANEL_NODE_TERMINAL_CONFIG" ]; then
				kpanel_node_safe_regular_file "$KPANEL_NODE_TERMINAL_CONFIG" || return 1
				rm -f -- "$KPANEL_NODE_TERMINAL_CONFIG" || return 1
			fi
			;;
		*) return 1 ;;
	esac
	kpanel_node_write_fingerprint "$fingerprint" || return 1
	kpanel_node_clear_enrollment_stage
}

kpanel_node_stop_runtime() {
	local service
	for service in kejilion-node.service kejilion-node-terminal.service kejilion-node-ssh-login.service "$KPANEL_NODE_FILE_SERVICE"; do
		kpanel_node_service_action stop "$service" >/dev/null 2>&1 || true
	done
}

kpanel_node_activate() {
	kpanel_node_service_reload_manager || return 1
	if [ -f "$KPANEL_NODE_TERMINAL_CONFIG" ]; then
		kpanel_node_service_action enable kejilion-node-terminal.service || return 1
	else
		kpanel_node_service_action disable kejilion-node-terminal.service >/dev/null 2>&1 || true
		kpanel_node_service_action stop kejilion-node-terminal.service >/dev/null 2>&1 || true
	fi
	kpanel_node_service_action enable kejilion-node.service || return 1
	kpanel_node_service_action enable kejilion-node-ssh-login.service || return 1
	kpanel_node_update_schedule_enable || return 1
	if [ -f "$KPANEL_NODE_TERMINAL_CONFIG" ]; then
		if ! kpanel_node_service_action start kejilion-node-terminal.service; then
			echo "KPanel 轻量节点终端 broker 启动失败；文件管理和遥测服务仍将继续。" >&2
		fi
	fi
	if ! kpanel_node_service_action start kejilion-node-ssh-login.service; then
		echo "KPanel SSH 登录采集服务启动失败；普通遥测仍将继续。" >&2
	fi
	kpanel_node_service_action start kejilion-node.service || return 1
	kpanel_node_update_schedule_start || return 1
	if [ -f "$KPANEL_NODE_TERMINAL_CONFIG" ] && ! kpanel_node_service_action is-active kejilion-node-terminal.service >/dev/null; then
		echo "KPanel 轻量节点终端 broker 当前不可用；文件管理和遥测服务仍在运行。" >&2
	fi
	kpanel_node_service_action enable "$KPANEL_NODE_FILE_SERVICE" || return 1
	{ kpanel_node_service_action start "$KPANEL_NODE_FILE_SERVICE" >/dev/null 2>&1 || true; }
	if ! kpanel_node_service_action is-active kejilion-node-ssh-login.service >/dev/null; then
		echo "KPanel SSH 登录采集服务当前不可用；普通遥测仍在运行。" >&2
	fi
	if [ "$KPANEL_NODE_INIT_SYSTEM" = procd ]; then
		local attempt
		for attempt in {1..20}; do
			if kpanel_node_service_action is-active kejilion-node.service >/dev/null; then
				sleep 0.25
				kpanel_node_service_action is-active kejilion-node.service >/dev/null && return 0
			fi
			sleep 0.25
		done
		return 1
	fi
	kpanel_node_service_action is-active kejilion-node.service >/dev/null
}

kpanel_node_join() {
	(
	local token="${1:-}" node_name="" fingerprint="" saved_fingerprint="" staged_fingerprint="" update_mode=install
	local enrollment_output="" node_id="" node_version="" batch_token=false enroll_required=false
	local -a enrollment_attempt_args=()
	shift || true
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--name)
				[ "$#" -ge 2 ] && [ -n "$2" ] || { echo "轻量节点名称无效。" >&2; return 2; }
				node_name="$2"
				shift 2
				;;
			*) echo "轻量节点接入参数无效。" >&2; return 2 ;;
		esac
	done
	kpanel_node_paths
	case "$token" in
		kpl1.*) ;;
		kpb1.*) batch_token=true ;;
		*) echo "轻量节点接入授权无效。" >&2; return 2 ;;
	esac
	[ "${#token}" -le 2048 ] && [[ "$token" =~ ^kp[lb]1\.[A-Za-z0-9_-]+$ ]] || {
		echo "轻量节点接入授权无效。" >&2
		return 2
	}
	if [ -n "$node_name" ]; then
		[ "${#node_name}" -le 80 ] && [[ "$node_name" != *[[:cntrl:]]* ]] || {
			echo "轻量节点名称无效。" >&2
			return 2
		}
	fi
	kpanel_node_ensure_dependencies || return 1
	kpanel_node_preflight || return 1
	if [ -z "$node_name" ]; then
		node_name="$(hostname 2>/dev/null | LC_ALL=C tr -cd '[:alnum:]_. -' | cut -c1-80)"
	fi
	kpanel_node_lock || return 1
	if [ -e "$KPANEL_NODE_CONFIG" ]; then
		if [ -f "$KPANEL_NODE_CONFIG" ] && [ ! -L "$KPANEL_NODE_CONFIG" ] && [ -x "$KPANEL_NODE_BINARY" ]; then
			update_mode=update
		else
			echo "本机存在不完整的 KPanel 节点配置；请先执行 k kpanel node uninstall。" >&2
			return 1
		fi
	fi
	echo "正在接入 KPanel 轻量节点，请稍候..."
	kpanel_node_ensure_account || return 1
	"$KPANEL_NODE_INSTALL_BIN" -d -o root -g kejilion-node -m 0750 "$KPANEL_NODE_CONFIG_DIR" || return 1
	kpanel_node_validate_config_dir || {
		echo "KPanel 节点配置目录不安全，拒绝继续。" >&2
		return 1
	}
	if ! kpanel_node_write_updater || ! KPANEL_NODE_QUIET=1 "$KPANEL_NODE_UPDATER" "$update_mode"; then
		# Preserve updater locks and migration identity; another updater may own
		# them. The transactional updater already preserves the previous binary.
		echo "KPanel 轻量节点安装未完成；请根据上面的提示处理后，再次执行接入命令。" >&2
		return 1
	fi
	fingerprint="$(printf '%s' "$token" | sha256sum | awk '{print $1}')"
	saved_fingerprint="$(kpanel_node_read_fingerprint "$KPANEL_NODE_ENROLLMENT_FINGERPRINT" 2>/dev/null || true)"
	if [ "$saved_fingerprint" = "$fingerprint" ] && kpanel_node_safe_regular_file "$KPANEL_NODE_CONFIG"; then
		kpanel_node_clear_enrollment_stage || return 1
	else
		kpanel_node_stage_paths
		staged_fingerprint="$(kpanel_node_read_fingerprint "$KPANEL_NODE_STAGE_TOKEN" 2>/dev/null || true)"
		if [ "$staged_fingerprint" != "$fingerprint" ]; then
			kpanel_node_clear_enrollment_stage || {
				echo "本机存在无法安全恢复的 KPanel 节点授权暂存；请检查 ${KPANEL_NODE_ENROLLMENT_STAGE}。" >&2
				return 1
			}
			"$KPANEL_NODE_INSTALL_BIN" -d -o root -g root -m 0700 "$KPANEL_NODE_ENROLLMENT_STAGE" || return 1
			printf '%s\n' "$fingerprint" >"$KPANEL_NODE_STAGE_TOKEN" || return 1
			chmod 0600 "$KPANEL_NODE_STAGE_TOKEN" || return 1
			enroll_required=true
		elif [ "$batch_token" = true ] &&
			[ ! -e "$KPANEL_NODE_STAGE_CONFIG" ] && [ ! -L "$KPANEL_NODE_STAGE_CONFIG" ] &&
			[ ! -e "$KPANEL_NODE_STAGE_CONFIG_SHA" ] && [ ! -L "$KPANEL_NODE_STAGE_CONFIG_SHA" ]; then
			if [ -e "$KPANEL_NODE_STAGE_BATCH_ATTEMPT" ] || [ -L "$KPANEL_NODE_STAGE_BATCH_ATTEMPT" ]; then
				kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_BATCH_ATTEMPT" || {
					echo "本机存在无法安全恢复的 KPanel 批量接入状态；请检查 ${KPANEL_NODE_ENROLLMENT_STAGE}。" >&2
					return 1
				}
			fi
			enroll_required=true
		fi
		if [ "$enroll_required" = true ]; then
			if [ "$batch_token" = true ]; then
				enrollment_attempt_args=(--attempt-file "$KPANEL_NODE_STAGE_BATCH_ATTEMPT")
			fi
			if ! enrollment_output="$("$KPANEL_NODE_BINARY" enroll --token "$token" --name "$node_name" --config "$KPANEL_NODE_STAGE_CONFIG" --terminal-config "$KPANEL_NODE_STAGE_TERMINAL" "${enrollment_attempt_args[@]}")"; then
				if kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_CONFIG" && [ -s "$KPANEL_NODE_STAGE_CONFIG" ]; then
					echo "新节点授权已取得但本地保存未完成，原有连接保持不变；再次执行同一条命令可继续。" >&2
					return 1
				fi
				if [ "$batch_token" = true ] && kpanel_node_safe_regular_file "$KPANEL_NODE_STAGE_BATCH_ATTEMPT"; then
					echo "批量接入请求尚未确认，已安全保留本机身份；再次执行同一条命令可继续。" >&2
					return 1
				fi
				kpanel_node_clear_enrollment_stage || true
				echo "新节点授权未生效，原有连接保持不变；请重新生成命令后重试。" >&2
				return 1
			fi
			case "$enrollment_output" in
				"KPanel lightweight node enrolled: "*)
					node_id="${enrollment_output##*: }"
					printf '%s' "$node_id" | grep -Eq '^[0-9a-f]{32}$' || node_id=""
					;;
			esac
			kpanel_node_prepare_stage_manifest || return 1
		fi
		if ! kpanel_node_finalize_enrollment "$fingerprint"; then
			echo "新节点授权已取得，但安全切换未完成；再次执行同一条命令可继续。" >&2
			return 1
		fi
	fi
	kpanel_node_stop_runtime
	if ! kpanel_node_write_units; then
		echo "节点授权已保存，但 ${KPANEL_NODE_INIT_SYSTEM} 服务定义写入失败；再次执行接入命令可继续。" >&2
		return 1
	fi
	if ! kpanel_node_activate; then
		echo "KPanel 轻量节点授权已保存，但服务启动失败；修复 ${KPANEL_NODE_INIT_SYSTEM} 后再次执行接入命令即可续装。" >&2
		return 1
	fi
	node_version="$("$KPANEL_NODE_BINARY" version 2>/dev/null | awk 'NR == 1 { print $1; exit }' || true)"
	echo
	echo "✓ KPanel 轻量节点接入成功"
	[ -z "$node_id" ] || echo "  节点 ID：${node_id}"
	[ -z "$node_version" ] || echo "  版本：${node_version}"
	echo "  服务：运行中"
	echo "  自动更新：已启用"
	)
}

kpanel_node_status() {
	kpanel_node_paths
	[ -x "$KPANEL_NODE_BINARY" ] || {
		echo "KPanel 轻量节点未安装。" >&2
		return 1
	}
	kpanel_node_detect_init_system || return 1
	"$KPANEL_NODE_BINARY" version
	kpanel_node_service_action status kejilion-node.service
	main_status=$?
	for service in kejilion-node-terminal.service kejilion-node-file.service kejilion-node-ssh-login.service; do
		kpanel_node_service_action status "$service" || true
	done
	if [ "$KPANEL_NODE_INIT_SYSTEM" = systemd ]; then
		kpanel_node_service_action status kejilion-node-update.timer || true
	elif [ "$KPANEL_NODE_INIT_SYSTEM" = procd ]; then
		kpanel_node_service_action status cron || true
		if [ -x "$KPANEL_NODE_UPDATE_CRON" ] && kpanel_node_procd_trusted_path "$KPANEL_NODE_UPDATE_CRON" &&
			grep -Fxq "$(kpanel_node_procd_cron_line)" "$KPANEL_NODE_CRONTAB"; then
			echo "KPanel lightweight node updater: enabled (cron)"
		else
			echo "KPanel lightweight node updater: disabled or unavailable" >&2
		fi
	else
		kpanel_node_service_action status crond || true
		if [ -x "$KPANEL_NODE_UPDATE_PERIODIC" ] && [ ! -L "$KPANEL_NODE_UPDATE_PERIODIC" ]; then
			echo "KPanel lightweight node updater: enabled (${KPANEL_NODE_UPDATE_PERIODIC})"
		else
			echo "KPanel lightweight node updater: disabled" >&2
		fi
	fi
	local health_output
	# Old release binaries do not support this optional read-only summary yet.
	if health_output="$("$KPANEL_NODE_BINARY" health 2>/dev/null)"; then printf '%s\n' "$health_output"; fi
	return "$main_status"
}

kpanel_node_update() {
	(
	kpanel_node_paths
	kpanel_node_preflight || return 1
	kpanel_node_lock || return 1
	[ -x "$KPANEL_NODE_UPDATER" ] || {
		echo "KPanel 轻量节点未安装。" >&2
		return 1
	}
	kpanel_node_write_updater || return 1
	"$KPANEL_NODE_UPDATER" update || return 1
	kpanel_node_write_units || return 1
	kpanel_node_activate || return 1
	)
}

kpanel_node_clear_monitoring_relay() {
	local directory=/run/kejilion-node-monitoring path
	[ -e "$directory" ] || [ -L "$directory" ] || return 0
	# An unrecognized entry is preserved; no recursive removal of runtime data.
	[ -d "$directory" ] && [ ! -L "$directory" ] && [ "$(stat -c '%u:%a' "$directory")" = 0:750 ] || return 1
	for path in "$directory/check-status.json" "$directory/procd-health.json"; do
		[ -e "$path" ] || [ -L "$path" ] || continue
		kpanel_node_safe_regular_file "$path" || return 1
	done
	rm -f -- "$directory/check-status.json" "$directory/procd-health.json" || return 1
	rmdir -- "$directory" 2>/dev/null || true
}

kpanel_node_uninstall() {
	(
	kpanel_node_paths
	[ "$(id -u)" = "0" ] || {
		echo "卸载 KPanel 轻量节点需要 root 权限。" >&2
		return 1
	}
	kpanel_node_lock || return 1
	kpanel_node_detect_init_system >/dev/null 2>&1 || true
	# Remove only our exact cron entry even if procd/ubus is currently broken.
	kpanel_node_procd_cron_write remove || { echo "无法安全移除 KPanel 自动更新计划，卸载已停止。" >&2; return 1; }
	if [ -n "$KPANEL_NODE_INIT_SYSTEM" ]; then
		for service in kejilion-node.service kejilion-node-terminal.service kejilion-node-ssh-login.service kejilion-node-file.service; do
			kpanel_node_service_action stop "$service" >/dev/null 2>&1 || true
			kpanel_node_service_action disable "$service" >/dev/null 2>&1 || true
		done
		kpanel_node_update_schedule_stop >/dev/null 2>&1 || true
		if ! kpanel_node_update_schedule_disable; then
			echo "无法安全移除 KPanel 自动更新计划，卸载已停止。" >&2
			return 1
		fi
	fi
	rm -f -- /etc/systemd/system/kejilion-node.service \
		/etc/systemd/system/kejilion-node-terminal.service \
		"$KPANEL_NODE_SSH_LOGIN_SERVICE" \
		/etc/systemd/system/kejilion-node-file.service \
		/etc/systemd/system/kejilion-node-update.service \
		/etc/systemd/system/kejilion-node-update.timer \
		/etc/init.d/kejilion-node \
		/etc/init.d/kejilion-node-terminal \
		/etc/init.d/kejilion-node-ssh-login \
		/etc/init.d/kejilion-node-file \
		"$KPANEL_NODE_UPDATE_PERIODIC"
	kpanel_node_clear_monitoring_relay || echo "KPanel 状态中继目录存在未知权限或链接，已保留供人工检查。" >&2
	rm -rf -- "$KPANEL_NODE_HOME" "$KPANEL_NODE_CONFIG_DIR"
	rmdir -- "$KPANEL_NODE_SSH_LOGIN_RUNTIME" 2>/dev/null || true
	[ "$KPANEL_NODE_INIT_SYSTEM" != systemd ] || kpanel_node_service_reload_manager >/dev/null 2>&1 || true
	echo "KPanel 轻量节点已从本机卸载；中心端的离线记录需在集群页面删除。"
	)
}

kpanel_node_dispatch() {
	local action="${1:-}"
	shift || true
	case "$action" in
		join) kpanel_node_join "$@" ;;
		status) kpanel_node_status ;;
		update) kpanel_node_update ;;
		uninstall|remove) kpanel_node_uninstall ;;
		*)
			echo "用法: k kpanel node join <授权> | status | update | uninstall" >&2
			return 2
			;;
	esac
}
