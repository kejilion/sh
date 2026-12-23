#!/bin/bash
# kejilion.sh module: kpanel_tuning
kj_require kpanel_common core || return 1

auto_optimize_dns() {
	# 获取国家代码（如 CN、US 等）
	local country=$(curl -fs --max-time 5 --max-filesize 64 https://ipinfo.io/country)

	# 根据国家设置 DNS
	if [ "$country" = "CN" ]; then
		local dns1_ipv4="223.5.5.5"
		local dns2_ipv4="183.60.83.19"
		local dns1_ipv6="2400:3200::1"
		local dns2_ipv6="2400:da00::6666"
	else
		local dns1_ipv4="1.1.1.1"
		local dns2_ipv4="8.8.8.8"
		local dns1_ipv6="2606:4700:4700::1111"
		local dns2_ipv6="2001:4860:4860::8888"
	fi

	set_dns


}

prefer_ipv4() {
grep -q '^precedence ::ffff:0:0/96  100' /etc/gai.conf 2>/dev/null \
	|| echo 'precedence ::ffff:0:0/96  100' >> /etc/gai.conf
echo "已切换为 IPv4 优先"
send_stats "已切换为 IPv4 优先"
}

kpanel_system_tuning_error() { printf '错误: %s\n' "$1" >&2; }

kpanel_system_tuning_valid_item() {
	case "$1" in
		system-update|system-cleanup|swap-1g|ssh-port-5522|ssh-defense|firewall-open-all|bbr|timezone-shanghai|dns-auto|ipv4-preferred|basic-tools|kernel-auto) return 0 ;;
		*) return 1 ;;
	esac
}

kpanel_system_tuning_run_command() {
	(
		unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
		"$@"
	)
}

kpanel_system_tuning_curl() {
	kpanel_system_tuning_run_command curl --proxy '' --noproxy '*' "$@"
}

kpanel_system_tuning_download_verified() {
	local url="$1" expected="$2" output="$3" actual size
	kpanel_system_tuning_curl --fail --silent --show-error --location --max-time 120 --output "$output" "$url" || return 1
	[ -f "$output" ] && [ ! -L "$output" ] || return 1
	size="$(wc -c < "$output" | tr -d '[:space:]')"
	[[ "$size" =~ ^[0-9]+$ ]] && [ "$size" -gt 0 ] && [ "$size" -le 1048576 ] || return 1
	actual="$(sha256sum -- "$output" | awk '{print $1}')"
	[ "$actual" = "$expected" ]
}

kpanel_system_tuning_switch_mirror() {
	preserve_armbian_mirrors && return 0
	local script country url
	script="$(mktemp /tmp/kejilion-system-tuning-mirror.XXXXXX)" || return 1
	url="${gh_proxy}raw.githubusercontent.com/SuperManito/LinuxMirrors/${KPANEL_SYSTEM_TUNING_MIRROR_COMMIT}/ChangeMirrors.sh"
	kpanel_system_tuning_download_verified "$url" "$KPANEL_SYSTEM_TUNING_MIRROR_SHA256" "$script" || { rm -f -- "$script"; return 1; }
	country="$(kpanel_system_tuning_curl --fail --silent --show-error --max-time 10 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)"
	if [ "$country" = CN ]; then
		kpanel_system_tuning_run_command linuxmirrors_run_script "$script" --source mirrors.huaweicloud.com --protocol https --use-intranet-source false --backup true --upgrade-software false --clean-cache false --ignore-backup-tips --install-epel false --pure-mode
	elif grep -qi oracle /etc/os-release 2>/dev/null; then
		kpanel_system_tuning_run_command linuxmirrors_run_script "$script" --source mirrors.xtom.com --protocol https --use-intranet-source false --backup true --upgrade-software false --clean-cache false --ignore-backup-tips --install-epel false --pure-mode
	else
		kpanel_system_tuning_run_command linuxmirrors_run_script "$script" --use-official-source true --protocol https --use-intranet-source false --backup true --upgrade-software false --clean-cache false --ignore-backup-tips --install-epel false --pure-mode
	fi
	local result=$?
	rm -f -- "$script"
	return "$result"
}

kpanel_system_tuning_kernel_auto() {
	local script url
	mkdir -p /etc/sysctl.d /etc/modules-load.d || {
		kpanel_system_tuning_error "内核参数配置目录无法创建"
		return 1
	}
	script="$(mktemp /tmp/kejilion-system-tuning-network.XXXXXX)" || return 1
	url="${gh_proxy}raw.githubusercontent.com/kejilion/sh/${KPANEL_SYSTEM_TUNING_NETWORK_COMMIT}/network-optimize.sh"
	kpanel_system_tuning_download_verified "$url" "$KPANEL_SYSTEM_TUNING_NETWORK_SHA256" "$script" || { rm -f -- "$script"; return 1; }
	kpanel_system_tuning_run_command bash "$script"
	local result=$?
	rm -f -- "$script"
	return "$result"
}

kpanel_system_tuning_firewall_open_all() {
	local version
	if ! command -v iptables >/dev/null 2>&1 ||
		! command -v iptables-save >/dev/null 2>&1 ||
		! command -v iptables-restore >/dev/null 2>&1; then
		install iptables || {
			kpanel_system_tuning_error "iptables 兼容工具安装失败"
			return 1
		}
	fi
	check_crontab_installed || {
		kpanel_system_tuning_error "iptables 持久化依赖 crontab/crond 不可用"
		return 1
	}
	version="$(kpanel_system_resource_firewall_version)" || return 1
	kpanel_system_resource_firewall_action open-all "$version" >&2
}

kpanel_system_tuning_swap_1g_ready() {
	local swapfile="${1:-/swapfile}" swaps="${2:-/proc/swaps}" fstab="${3:-/etc/fstab}" size
	[ -f "$swapfile" ] && [ ! -L "$swapfile" ] || return 1
	size="$(stat -c '%s' -- "$swapfile" 2>/dev/null)"
	[ "$size" = 1073741824 ] || return 1
	awk -v path="$swapfile" 'NR > 1 && $1 == path { found=1 } END { exit !found }' "$swaps" 2>/dev/null || return 1
	awk -v path="$swapfile" '$1 == path && $2 == "swap" { found=1 } END { exit !found }' "$fstab" 2>/dev/null
}

kpanel_system_tuning_dns_auto() {
	local country dns1_ipv4 dns2_ipv4 dns1_ipv6 dns2_ipv6
	local dns=()
	if ! command -v chattr >/dev/null 2>&1; then
		install e2fsprogs || {
			kpanel_system_tuning_error "DNS 依赖 e2fsprogs/chattr 安装失败"
			return 1
		}
	fi
	country="$(curl --fail --silent --show-error --max-time 10 https://ipinfo.io/country 2>/dev/null | tr -d '\r\n' || true)"
	if [ "$country" = CN ]; then
		dns1_ipv4="223.5.5.5"
		dns2_ipv4="183.60.83.19"
		dns1_ipv6="2400:3200::1"
		dns2_ipv6="2400:da00::6666"
	else
		dns1_ipv4="1.1.1.1"
		dns2_ipv4="8.8.8.8"
		dns1_ipv6="2606:4700:4700::1111"
		dns2_ipv6="2001:4860:4860::8888"
	fi
	ip_address
	[ -n "$ipv4_address" ] && dns+=("$dns1_ipv4" "$dns2_ipv4")
	[ -n "$ipv6_address" ] && dns+=("$dns1_ipv6" "$dns2_ipv6")
	[ "${#dns[@]}" -gt 0 ] || dns=("$dns1_ipv4" "$dns2_ipv4")
	KJ_DNS_NONINTERACTIVE=1 kpanel_set_dns_noninteractive "${dns[@]}"
}

kpanel_system_tuning_has_package_manager() {
	local mode="$1" command_name
	local commands=(dnf yum apt apk pacman zypper opkg)
	[ "$mode" = cleanup ] && commands+=(pkg)
	for command_name in "${commands[@]}"; do
		command -v "$command_name" >/dev/null 2>&1 && return 0
	done
	return 1
}

kpanel_system_tuning_ssh_server_ready() {
	local config="${KPANEL_SYSTEM_TUNING_SSHD_CONFIG:-/etc/ssh/sshd_config}"
	[ -f "$config" ] && [ ! -L "$config" ] &&
		command -v sshd >/dev/null 2>&1 && command -v ss >/dev/null 2>&1
}

kpanel_system_tuning_prepare_ssh_service() {
	local run_dir="${KPANEL_SYSTEM_TUNING_SSHD_RUN_DIR:-/run/sshd}"
	local systemd_dir="${KPANEL_SYSTEM_TUNING_SYSTEMD_DIR:-/run/systemd/system}"
	local alias_path="${KPANEL_SYSTEM_TUNING_SSHD_UNIT_ALIAS:-/etc/systemd/system/sshd.service}"
	local fragment systemctl_bin
	mkdir -p -- "$run_dir" && chmod 0755 "$run_dir" || return 1
	systemctl_bin="$(type -P systemctl 2>/dev/null || true)"
	if [ -n "$systemctl_bin" ] && [ -d "$systemd_dir" ]; then
		if "$systemctl_bin" cat ssh.service >/dev/null 2>&1; then
			if ! "$systemctl_bin" cat sshd.service >/dev/null 2>&1; then
				fragment="$("$systemctl_bin" show -p FragmentPath --value ssh.service 2>/dev/null)"
				case "$fragment" in /lib/systemd/system/*|/usr/lib/systemd/system/*) ;; *) return 1 ;; esac
				ln -sfn -- "$fragment" "$alias_path" || return 1
				"$systemctl_bin" daemon-reload || return 1
			fi
			if "$systemctl_bin" cat ssh.socket >/dev/null 2>&1; then
				"$systemctl_bin" disable ssh.socket >/dev/null 2>&1 || return 1
				"$systemctl_bin" stop ssh.socket >/dev/null 2>&1 || return 1
				if ! "$systemctl_bin" enable --now ssh.service >/dev/null 2>&1; then
					"$systemctl_bin" enable --now ssh.socket >/dev/null 2>&1 || true
					return 1
				fi
			else
				"$systemctl_bin" enable --now ssh.service >/dev/null 2>&1 || return 1
			fi
		else
			"$systemctl_bin" enable --now sshd.service >/dev/null 2>&1 || return 1
		fi
	elif command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1; then
		rc-update add sshd default >/dev/null 2>&1 || return 1
		rc-service sshd start >/dev/null 2>&1 || return 1
	else
		return 1
	fi
}

kpanel_system_tuning_ensure_ssh_server() {
	local package_name
	if ! kpanel_system_tuning_ssh_server_ready; then
		if command -v apt >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1 ||
			command -v yum >/dev/null 2>&1 || command -v zypper >/dev/null 2>&1 ||
			command -v opkg >/dev/null 2>&1; then
			package_name=openssh-server
		elif command -v apk >/dev/null 2>&1 || command -v pacman >/dev/null 2>&1; then
			package_name=openssh
		else
			kpanel_system_tuning_error "当前系统没有受支持的 OpenSSH Server 安装适配器"
			return 1
		fi
		install "$package_name" || {
			kpanel_system_tuning_error "OpenSSH Server 安装失败"
			return 1
		}
	fi
	kpanel_system_tuning_ssh_server_ready || {
		kpanel_system_tuning_error "OpenSSH Server 安装后配置或工具仍不可用"
		return 1
	}
	kpanel_system_tuning_prepare_ssh_service || {
		kpanel_system_tuning_error "OpenSSH Server 运行环境准备失败"
		return 1
	}
}

kpanel_system_tuning_item_ready() {
	local item="$1" command_name
	case "$item" in
		swap-1g) kpanel_system_tuning_swap_1g_ready ;;
		ssh-port-5522) sshd -T 2>/dev/null | grep -Eq '^port 5522$' ;;
		ssh-defense) kpanel_f2b_enabled >/dev/null 2>&1 ;;
		firewall-open-all) iptables-save 2>/dev/null | awk '$0=="*filter"{f=1;next} f&&$0=="COMMIT"{exit} f&&/^:INPUT /{i=$2} f&&/^:FORWARD /{w=$2} END{exit !(i=="ACCEPT"&&w=="ACCEPT")}' ;;
		bbr) [ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" = bbr ] && [ "$(sysctl -n net.core.default_qdisc 2>/dev/null)" = fq ] ;;
		timezone-shanghai) [ "$(timedatectl show -p Timezone --value 2>/dev/null)" = Asia/Shanghai ] ;;
		ipv4-preferred) grep -Eq '^precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100([[:space:]]|$)' /etc/gai.conf 2>/dev/null ;;
		basic-tools) for command_name in docker wget sudo tar unzip socat btop nano vim; do command -v "$command_name" >/dev/null 2>&1 || return 1; done ;;
		kernel-auto) [ -s /etc/sysctl.d/99-network-optimize.conf ] || { [ -s /etc/sysctl.conf ] && grep -q 'net.core.default_qdisc' /etc/sysctl.conf 2>/dev/null; } ;;
		*) return 1 ;;
	esac
}

kpanel_system_tuning_collect() {
	local canonical item state
	TUNING_ITEMS=()
	for item in system-update system-cleanup swap-1g ssh-port-5522 ssh-defense firewall-open-all bbr timezone-shanghai dns-auto ipv4-preferred basic-tools kernel-auto; do
		state=pending
		kpanel_system_tuning_item_ready "$item" && state=ready
		TUNING_ITEMS+=("$item:$state")
	done
	canonical="$(mktemp /tmp/kejilion-system-tuning-version.XXXXXX)" || return 1
	printf '%s\n' "${TUNING_ITEMS[@]}" > "$canonical"
	TUNING_VERSION="$(sha256sum -- "$canonical" 2>/dev/null | awk '{print $1}')"
	rm -f -- "$canonical"
	[[ "$TUNING_VERSION" =~ ^[0-9a-f]{64}$ ]]
}

kpanel_system_tuning_emit() {
	local status="$1" selected="${2:-}" item
	kpanel_system_tuning_collect || { TUNING_VERSION="$(kpanel_system_resource_zero_version)"; TUNING_ITEMS=(); }
	printf 'KPANEL_SYSTEM_TUNING_STATUS=%s\n' "$status"
	printf 'KPANEL_SYSTEM_TUNING_VERSION=%s\n' "$TUNING_VERSION"
	[ -z "$selected" ] || printf 'KPANEL_SYSTEM_TUNING_SELECTED=%s\n' "$selected"
	for item in "${TUNING_ITEMS[@]}"; do printf 'KPANEL_SYSTEM_TUNING_ITEM=%s\n' "$item"; done
}

kpanel_system_tuning_run_item() {
	case "$1" in
		system-update)
			kpanel_system_tuning_has_package_manager update || { kpanel_system_tuning_error "当前系统没有受支持的软件包管理器"; return 1; }
			# 更新源优化保持尽力执行，不因其返回码中断一条龙调优。
			kpanel_system_tuning_switch_mirror || true
			kpanel_system_tuning_run_command linux_update || { kpanel_system_tuning_error "系统软件包更新失败"; return 1; }
			;;
		system-cleanup)
			kpanel_system_tuning_has_package_manager cleanup || { kpanel_system_tuning_error "当前系统没有受支持的清理适配器"; return 1; }
			linux_clean || { kpanel_system_tuning_error "系统清理失败"; return 1; }
			;;
		swap-1g) add_swap 1024 ;;
		ssh-port-5522) kpanel_system_tuning_ensure_ssh_server && KJ_SSH_PORT_NONINTERACTIVE=1 kpanel_ssh_port_noninteractive 5522 ;;
		ssh-defense) kpanel_f2b_manager_service_action enable && kpanel_f2b_enabled ;;
		firewall-open-all) kpanel_system_tuning_firewall_open_all ;;
		bbr) bbr_on ;;
		timezone-shanghai) set_timedate Asia/Shanghai ;;
		dns-auto) kpanel_system_tuning_dns_auto ;;
		ipv4-preferred) prefer_ipv4 ;;
		basic-tools)
			local tool missing_tools=()
			install_docker || true
			for tool in wget sudo tar unzip socat btop nano vim; do
				install "$tool" || true
			done
			for tool in docker wget sudo tar unzip socat btop nano vim; do
				command -v "$tool" >/dev/null 2>&1 || missing_tools+=("$tool")
			done
			if [ "${#missing_tools[@]}" -gt 0 ]; then
				echo "提示: 以下基础工具未安装成功: ${missing_tools[*]}。" >&2
			fi
			;;
		kernel-auto) kpanel_system_tuning_kernel_auto ;;
		*) return 2 ;;
	esac
}

kpanel_system_tuning_menu_item() {
	local item="$1" index="$2" label="$3"
	echo "------------------------------------------------"
	if ! kpanel_system_tuning_run_item "$item"; then
		echo -e "[${gl_hong}FAIL${gl_bai}] ${index}/12. ${label}，一条龙调优已停止"
		return 1
	fi
	if [ "$item" = basic-tools ] && ! kpanel_system_tuning_item_ready "$item"; then
		echo -e "[${gl_huang}WARN${gl_bai}] ${index}/12. ${label}，部分工具未安装，继续调优"
		return 0
	fi
	case "$item" in system-update|system-cleanup|dns-auto) ;; *)
		if ! kpanel_system_tuning_item_ready "$item"; then
			echo -e "[${gl_hong}FAIL${gl_bai}] ${index}/12. ${label}，完成态回读失败，一条龙调优已停止"
			return 1
		fi
	;; esac
	echo -e "[${gl_lv}OK${gl_bai}] ${index}/12. ${label}"
}

kpanel_system_tuning_apply_item() {
	local item="$1" status=applied
	if kpanel_system_tuning_item_ready "$item"; then
		status=unchanged
	elif ! kpanel_system_tuning_run_item "$item" >&2; then
		kpanel_system_tuning_emit needs-attention "$item"
		return 1
	fi
	case "$item" in system-update|system-cleanup|dns-auto|basic-tools) ;; *)
		kpanel_system_tuning_item_ready "$item" || { kpanel_system_tuning_emit needs-attention "$item"; return 1; }
	;; esac
	kpanel_system_tuning_emit "$status" "$item"
}

kpanel_system_tuning_dispatch() {
	local action="${1:-status}" item lock_file
	shift || true
	printf '%s\n' "KPANEL_SYSTEM_TUNING_PROTOCOL 1"
	[ "${KJ_SYSTEM_TUNING_NONINTERACTIVE:-}" = 1 ] || { kpanel_system_tuning_error "KPanel system-tuning 协议环境未启用"; return 2; }
	[ "$EUID" -eq 0 ] || { kpanel_system_tuning_error "KPanel system-tuning 协议必须以 root 运行"; return 1; }
	[ "$(uname -s)" = Linux ] || { kpanel_system_tuning_error "KPanel system-tuning 协议仅支持 Linux"; return 1; }
	case "$action" in
		status) [ "$#" -eq 0 ] || return 2; kpanel_system_tuning_emit ok; return $? ;;
		apply-item) [ "$#" -eq 1 ] && kpanel_system_tuning_valid_item "$1" || return 2; item="$1" ;;
		*) kpanel_system_tuning_error "用法: k kpanel system-tuning <status|apply-item item>"; return 2 ;;
	esac
	lock_file="$(kpanel_system_resource_prepare_lock_file)" || { kpanel_system_tuning_emit failed "$item"; return 1; }
	exec 9<>"$lock_file" || { kpanel_system_tuning_emit failed "$item"; return 1; }
	if ! flock -w 5 9; then kpanel_system_tuning_emit conflict "$item"; return 2; fi
	kpanel_system_tuning_apply_item "$item"
}

set_dns() {

ip_address

chattr -i /etc/resolv.conf
> /etc/resolv.conf

if [ -n "$ipv4_address" ]; then
	echo "nameserver $dns1_ipv4" >> /etc/resolv.conf
	echo "nameserver $dns2_ipv4" >> /etc/resolv.conf
fi

if [ -n "$ipv6_address" ]; then
	echo "nameserver $dns1_ipv6" >> /etc/resolv.conf
	echo "nameserver $dns2_ipv6" >> /etc/resolv.conf
fi

if [ ! -s /etc/resolv.conf ]; then
	echo "nameserver 223.5.5.5" >> /etc/resolv.conf
	echo "nameserver 8.8.8.8" >> /etc/resolv.conf
fi

chattr +i /etc/resolv.conf

}

kpanel_dns_is_ipv4() {
	local value="$1"
	local first second third fourth extra octet
	IFS=. read -r first second third fourth extra <<< "$value"
	[ -z "$extra" ] || return 1
	for octet in "$first" "$second" "$third" "$fourth"; do
		[[ "$octet" =~ ^[0-9]{1,3}$ ]] || return 1
		[ "$((10#$octet))" -le 255 ] || return 1
	done
}

kpanel_dns_is_ipv6() {
	local value="$1"
	[ ${#value} -le 45 ] &&
	[[ "$value" == *:* ]] &&
	[[ "$value" =~ ^[0-9A-Fa-f:.]+$ ]]
}

kpanel_dns_wsl_environment() {
	grep -qiE '(microsoft|wsl)' /proc/sys/kernel/osrelease 2>/dev/null ||
		uname -r 2>/dev/null | grep -qiE '(microsoft|wsl)'
}

kpanel_dns_wsl_persist_resolver() {
	local expected="$1" config="/etc/wsl.conf" state_dir="/etc/kpanel"
	local state_file="/etc/kpanel/resolv.conf" unit="/etc/systemd/system/kpanel-wsl-resolvconf.service"
	local desired

	desired="$(mktemp /etc/.wsl.conf.kpanel.XXXXXX)" || return 1
	if [ -f "$config" ]; then
		awk '
			BEGIN { in_network=0; inserted=0 }
			/^\[network\][[:space:]]*$/ {
				in_network=1; print
				if (!inserted) { print "generateResolvConf = false"; inserted=1 }
				next
			}
			/^\[/ { in_network=0; print; next }
			in_network && /^[[:space:]]*generateResolvConf[[:space:]]*=/ { next }
			{ print }
			END { if (!inserted) print "\n[network]\ngenerateResolvConf = false" }
		' "$config" > "$desired" || { rm -f "$desired"; return 1; }
	else
		printf '[network]\ngenerateResolvConf = false\n' > "$desired" || { rm -f "$desired"; return 1; }
	fi
	grep -q '^\[boot\][[:space:]]*$' "$desired" ||
		printf '\n[boot]\nsystemd = true\n' >> "$desired" || { rm -f "$desired"; return 1; }
	chmod 644 "$desired" && mv -f "$desired" "$config" || { rm -f "$desired"; return 1; }
	mkdir -p "$state_dir" || return 1
	printf '%s' "$expected" > "$state_file" || return 1
	chmod 644 "$state_file" || return 1
	printf '%s\n' \
		'[Unit]' \
		'Description=Restore KPanel managed WSL DNS' \
		'After=local-fs.target' \
		'Before=network-pre.target' \
		'' \
		'[Service]' \
		'Type=oneshot' \
		'ExecStart=/usr/bin/cp -f /etc/kpanel/resolv.conf /etc/resolv.conf' \
		'' \
		'[Install]' \
		'WantedBy=multi-user.target' > "$unit" || return 1
	chmod 644 "$unit" || return 1
	mkdir -p /etc/systemd/system/multi-user.target.wants || return 1
	ln -sfn "$unit" /etc/systemd/system/multi-user.target.wants/kpanel-wsl-resolvconf.service || return 1
	if systemctl daemon-reload >/dev/null 2>&1; then
		systemctl enable --now kpanel-wsl-resolvconf.service >/dev/null 2>&1 || return 1
	fi
}

kpanel_dns_restore_file() {
	local target="$1"
	local backup="$2"
	local existed="$3"
	local immutable="$4"

	chattr -i "$target" >/dev/null 2>&1 || true
	if [ "$existed" = "true" ]; then
		cp -p "$backup" "$target" || return 1
	else
		rm -f "$target" || return 1
	fi
	if [ "$immutable" = "true" ]; then
		chattr +i "$target" >/dev/null 2>&1 || return 1
	fi
}

kpanel_dns_write_static() {
	local target="/etc/resolv.conf"
	local parent desired backup old_mode old_immutable="false" existed="false" lock_dns="true"
	local expected="" value

	if [ -L "$target" ]; then
		target="$(readlink -f "$target")"
		[ -n "$target" ] || {
			echo "错误: /etc/resolv.conf 是失效的符号链接"
			return 1
		}
	fi
	parent="$(dirname "$target")"
	[ -d "$parent" ] || {
		echo "错误: DNS 配置目录不存在"
		return 1
	}
	kpanel_dns_wsl_environment && lock_dns="false"
	if [ "$lock_dns" = "true" ] && ! command -v chattr >/dev/null 2>&1; then
		kpanel_dns_wsl_environment || {
			echo "错误: chattr 不可用，无法保持 kejilion.sh DNS 生命周期语义"
			return 1
		}
		lock_dns="false"
	fi

	desired="$(mktemp "${parent}/.resolv.conf.kpanel.XXXXXX")" || return 1
	backup="$(mktemp "${parent}/.resolv.conf.backup.XXXXXX")" || {
		rm -f "$desired"
		return 1
	}
	for value in "$@"; do
		expected="${expected}nameserver ${value}"$'\n'
	done
	if [ "$lock_dns" = "false" ] && ! kpanel_dns_wsl_persist_resolver "$expected"; then
		rm -f "$desired" "$backup"
		echo "错误: WSL DNS 持久化配置失败"
		return 1
	fi
	printf '%s' "$expected" > "$desired" || {
		rm -f "$desired" "$backup"
		return 1
	}

	if [ -f "$target" ]; then
		existed="true"
		cp -p "$target" "$backup" || {
			rm -f "$desired" "$backup"
			return 1
		}
		old_mode="$(stat -c '%a' "$target" 2>/dev/null || printf '644')"
		chmod "$old_mode" "$desired" || {
			rm -f "$desired" "$backup"
			return 1
		}
		chown --reference="$target" "$desired" >/dev/null 2>&1 || true
		if [ "$lock_dns" = "true" ] && lsattr -d "$target" 2>/dev/null | awk '{print $1}' | grep -q 'i'; then
			old_immutable="true"
		fi
		if [ "$(cat "$target")"$'\n' = "$expected" ]; then
			if [ "$lock_dns" = "true" ] && ! chattr +i "$target" >/dev/null 2>&1; then
				if kpanel_dns_wsl_environment; then
					lock_dns="false"
				else
					rm -f "$desired" "$backup"
					echo "错误: 无法锁定 DNS 配置"
					return 1
				fi
			fi
			rm -f "$desired" "$backup"
			echo "KPANEL_DNS_MANAGER resolv.conf"
			echo "KPANEL_DNS_RESULT unchanged"
			return 0
		fi
		if [ "$lock_dns" = "true" ] && ! chattr -i "$target" >/dev/null 2>&1; then
			if kpanel_dns_wsl_environment; then
				lock_dns="false"
			else
				rm -f "$desired" "$backup"
				echo "错误: 无法解除现有 DNS 配置锁定"
				return 1
			fi
		fi
	else
		chmod 644 "$desired" || {
			rm -f "$desired" "$backup"
			return 1
		}
	fi

	if ! mv -f "$desired" "$target"; then
		kpanel_dns_restore_file "$target" "$backup" "$existed" "$old_immutable" || {
			rm -f "$desired" "$backup"
			echo "错误: DNS 写入失败且回滚失败，需要人工检查"
			return 1
		}
		rm -f "$desired" "$backup"
		echo "错误: DNS 写入或回读验证失败，已恢复原配置"
		return 1
	fi
	if [ "$lock_dns" = "true" ] && ! chattr +i "$target" >/dev/null 2>&1; then
		if kpanel_dns_wsl_environment; then
			lock_dns="false"
		else
			kpanel_dns_restore_file "$target" "$backup" "$existed" "$old_immutable" || {
				rm -f "$desired" "$backup"
				echo "错误: DNS 写入失败且回滚失败，需要人工检查"
				return 1
			}
			rm -f "$desired" "$backup"
			echo "错误: DNS 写入或回读验证失败，已恢复原配置"
			return 1
		fi
	fi
	if [ "$(cat "$target")"$'\n' != "$expected" ]; then
		kpanel_dns_restore_file "$target" "$backup" "$existed" "$old_immutable" || {
			rm -f "$desired" "$backup"
			echo "错误: DNS 写入失败且回滚失败，需要人工检查"
			return 1
		}
		rm -f "$desired" "$backup"
		echo "错误: DNS 写入或回读验证失败，已恢复原配置"
		return 1
	fi
	rm -f "$backup"
	echo "KPANEL_DNS_MANAGER resolv.conf"
	echo "KPANEL_DNS_RESULT applied"
}

kpanel_dns_write_systemd_resolved() {
	local config="/etc/systemd/resolved.conf.d/90-kpanel.conf"
	local parent desired backup existed="false" expected

	command -v systemctl >/dev/null 2>&1 || {
		echo "错误: systemctl 不可用"
		return 1
	}
	parent="$(dirname "$config")"
	mkdir -p "$parent" || return 1
	desired="$(mktemp "${parent}/.90-kpanel.conf.kpanel.XXXXXX")" || return 1
	backup="$(mktemp "${parent}/.90-kpanel.conf.backup.XXXXXX")" || {
		rm -f "$desired"
		return 1
	}
	expected="[Resolve]"$'\n'"DNS=$*"$'\n'"FallbackDNS="$'\n'
	printf '%s' "$expected" > "$desired" || {
		rm -f "$desired" "$backup"
		return 1
	}
	chmod 644 "$desired" || {
		rm -f "$desired" "$backup"
		return 1
	}
	if [ -f "$config" ]; then
		existed="true"
		cp -p "$config" "$backup" || {
			rm -f "$desired" "$backup"
			return 1
		}
		if [ "$(cat "$config")"$'\n' = "$expected" ]; then
			rm -f "$desired" "$backup"
			echo "KPANEL_DNS_MANAGER systemd-resolved"
			echo "KPANEL_DNS_RESULT unchanged"
			return 0
		fi
	fi
	if ! mv -f "$desired" "$config" ||
		! systemctl reload-or-restart systemd-resolved.service >/dev/null 2>&1 ||
		[ "$(cat "$config")"$'\n' != "$expected" ]; then
		if [ "$existed" = "true" ]; then
			cp -p "$backup" "$config" || {
				rm -f "$desired" "$backup"
				echo "错误: systemd-resolved DNS 回滚失败，需要人工检查"
				return 1
			}
		else
			rm -f "$config"
		fi
		systemctl reload-or-restart systemd-resolved.service >/dev/null 2>&1 || {
			rm -f "$desired" "$backup"
			echo "错误: systemd-resolved DNS 已恢复文件，但服务重载失败，需要人工检查"
			return 1
		}
		rm -f "$desired" "$backup"
		echo "错误: systemd-resolved DNS 写入或回读验证失败，已恢复原配置"
		return 1
	fi
	rm -f "$backup"
	echo "KPANEL_DNS_MANAGER systemd-resolved"
	echo "KPANEL_DNS_RESULT applied"
}

kpanel_set_dns_noninteractive() {
	[ "${KJ_DNS_NONINTERACTIVE:-}" = "1" ] || return 2
	[ "$EUID" -eq 0 ] || {
		echo "错误: KPanel DNS 协议必须以 root 运行"
		return 1
	}
	[ "$#" -ge 1 ] && [ "$#" -le 4 ] || {
		echo "错误: DNS 地址数量必须为 1-4 个"
		return 1
	}

	local ipv4_count=0 ipv6_count=0 value previous
	local normalized=()
	for value in "$@"; do
		[ -n "$value" ] && [ ${#value} -le 45 ] || {
			echo "错误: DNS 地址为空或过长"
			return 1
		}
		if kpanel_dns_is_ipv4 "$value"; then
			ipv4_count=$((ipv4_count + 1))
			[ "$ipv4_count" -le 2 ] || {
				echo "错误: IPv4 DNS 地址最多 2 个"
				return 1
			}
		elif kpanel_dns_is_ipv6 "$value"; then
			ipv6_count=$((ipv6_count + 1))
			[ "$ipv6_count" -le 2 ] || {
				echo "错误: IPv6 DNS 地址最多 2 个"
				return 1
			}
		else
			echo "错误: 无效的 DNS 地址"
			return 1
		fi
		for previous in "${normalized[@]}"; do
			[ "$previous" = "$value" ] && {
				echo "错误: DNS 地址不能重复"
				return 1
			}
		done
		normalized+=("$value")
	done

	local resolver_target
	resolver_target="$(readlink /etc/resolv.conf 2>/dev/null || true)"
	if [[ "${resolver_target,,}" == *systemd/resolve* ]]; then
		kpanel_dns_write_systemd_resolved "${normalized[@]}"
	else
		kpanel_dns_write_static "${normalized[@]}"
	fi
}

set_dns_ui() {
root_use
send_stats "优化DNS"
while true; do
	clear
	echo "优化DNS地址"
	echo "------------------------"
	echo "当前DNS地址"
	cat /etc/resolv.conf
	echo "------------------------"
	echo ""
	echo "1. 国外DNS优化: "
	echo " v4: 1.1.1.1 8.8.8.8"
	echo " v6: 2606:4700:4700::1111 2001:4860:4860::8888"
	echo "2. 国内DNS优化: "
	echo " v4: 223.5.5.5 183.60.83.19"
	echo " v6: 2400:3200::1 2400:da00::6666"
	echo "3. 手动编辑DNS配置"
	echo "------------------------"
	echo "0. 返回上一级选单"
	echo "------------------------"
	read -e -p "请输入你的选择: " Limiting
	case "$Limiting" in
	  1)
		local dns1_ipv4="1.1.1.1"
		local dns2_ipv4="8.8.8.8"
		local dns1_ipv6="2606:4700:4700::1111"
		local dns2_ipv6="2001:4860:4860::8888"
		set_dns
		send_stats "国外DNS优化"
		;;
	  2)
		local dns1_ipv4="223.5.5.5"
		local dns2_ipv4="183.60.83.19"
		local dns1_ipv6="2400:3200::1"
		local dns2_ipv6="2400:da00::6666"
		set_dns
		send_stats "国内DNS优化"
		;;
	  3)
		install nano
		chattr -i /etc/resolv.conf
		nano /etc/resolv.conf
		chattr +i /etc/resolv.conf
		send_stats "手动编辑DNS配置"
		;;
	  *)
		break
		;;
	esac
done

}

restart_ssh() {
	restart sshd ssh > /dev/null 2>&1

}

correct_ssh_config() {

	local sshd_config="/etc/ssh/sshd_config"


	if grep -Eq "^\s*PasswordAuthentication\s+no" "$sshd_config"; then
		sed -i -e 's/^\s*#\?\s*PermitRootLogin .*/PermitRootLogin prohibit-password/' \
			   -e 's/^\s*#\?\s*PasswordAuthentication .*/PasswordAuthentication no/' \
			   -e 's/^\s*#\?\s*PubkeyAuthentication .*/PubkeyAuthentication yes/' \
			   -e 's/^\s*#\?\s*ChallengeResponseAuthentication .*/ChallengeResponseAuthentication no/' "$sshd_config"
	else
		sed -i -e 's/^\s*#\?\s*PermitRootLogin .*/PermitRootLogin yes/' \
			   -e 's/^\s*#\?\s*PasswordAuthentication .*/PasswordAuthentication yes/' \
			   -e 's/^\s*#\?\s*PubkeyAuthentication .*/PubkeyAuthentication yes/' "$sshd_config"
	fi

	rm -rf /etc/ssh/sshd_config.d/* /etc/ssh/ssh_config.d/*
}

check_ssh_port_config() {
	# socket 首次激活 ssh.service 前，systemd 可能还没创建运行目录。
	if [ ! -d /run/sshd ] && command systemctl is-active --quiet ssh.socket 2>/dev/null; then
		mkdir -p -m 0755 /run/sshd || return 1
	fi
	sshd -t
}

restart_ssh_port() {
	if [ "$1" = socket ]; then
		# 重新运行 Ubuntu 的 SSH socket 生成器，并让 sshd 接收新的监听描述符。
		command systemctl daemon-reload &&
			command systemctl restart ssh.socket ssh.service
	elif command -v apk >/dev/null 2>&1; then
		service sshd restart
	elif command systemctl cat ssh.service >/dev/null 2>&1; then
		command systemctl restart ssh.service
	else
		command systemctl restart sshd.service
	fi
}

new_ssh_port() {
	local new_port="$1" config=/etc/ssh/sshd_config mode=service attempt
	[[ "$new_port" =~ ^[0-9]{1,5}$ ]] && [ "$new_port" -ge 1 ] && [ "$new_port" -le 65535 ] || return 1
	new_port=$((10#$new_port))
	command -v ss >/dev/null 2>&1 || { echo "检查 SSH 监听需要 ss（iproute2）。"; return 1; }
	[ -f "$config" ] && [ ! -L "$config" ] || return 1
	local listeners
	listeners=$(ss -H -ltnp "sport = :$new_port") || return 1
	if [ -n "$listeners" ] && ! grep -F '"sshd"' <<<"$listeners" >/dev/null; then
		echo "错误: TCP 端口 $new_port 已被占用，未修改 SSH 配置。"
		return 1
	fi
	check_ssh_port_config || return 1
	if command systemctl is-active --quiet ssh.socket 2>/dev/null; then
		mode=socket
	fi

	cp -p "$config" "$config.bak" || return 1
	if ! sed -i -e "1i Port $new_port" -e '/^[[:space:]]*[Pp][Oo][Rr][Tt][[:space:]=]/d' "$config" ||
		! grep -Fxq "Port $new_port" "$config" ||
		! sshd -t || ! open_port "$new_port"; then
		cp -p "$config.bak" "$config" || echo "错误: SSH 配置恢复失败，请检查 $config.bak"
		return 1
	fi

	if restart_ssh_port "$mode"; then
		for attempt in {1..10}; do
			if ssh_port_listening "$new_port"; then
				echo "SSH 端口已修改为: $new_port"
				echo "请保留当前连接，确认安全组和防火墙放行后，用新会话测试登录。"
				return 0
			fi
			sleep 0.2
		done
	fi
	echo "错误: SSH 新端口未进入监听状态，正在恢复原配置。"
	cp -p "$config.bak" "$config" && restart_ssh_port "$mode" ||
		echo "错误: SSH 恢复失败，请保持当前会话并检查 $config.bak 和服务状态。"
	return 1
}

kpanel_virus_scan_emit() {
	local status="$1" mode="${2:-}" report="/home/docker/clamav/log/scan.log"
	local scanned=0 infected=0 errors=0
	if [ -f "$report" ] && [ ! -L "$report" ]; then
		scanned="$(awk -F: '/^Scanned files:/ { gsub(/^[[:space:]]+/, "", $2); value=$2 } END { print value+0 }' "$report" 2>/dev/null)"
		infected="$(awk -F: '/^Infected files:/ { gsub(/^[[:space:]]+/, "", $2); value=$2 } END { print value+0 }' "$report" 2>/dev/null)"
		errors="$(awk -F: '/^Total errors:/ { gsub(/^[[:space:]]+/, "", $2); value=$2 } END { print value+0 }' "$report" 2>/dev/null)"
	fi
	printf '%s\n' \
		"KPANEL_VIRUS_SCAN_PROTOCOL $KPANEL_VIRUS_SCAN_PROTOCOL_VERSION" \
		"KPANEL_VIRUS_SCAN_STATUS=$status" \
		"KPANEL_VIRUS_SCAN_MODE=$mode" \
		"KPANEL_VIRUS_SCAN_SCANNED=$scanned" \
		"KPANEL_VIRUS_SCAN_INFECTED=$infected" \
		"KPANEL_VIRUS_SCAN_ERRORS=$errors" \
		"KPANEL_VIRUS_SCAN_REPORT=$report"
}

kpanel_virus_scan_prepare_log() {
	local root="/home/docker/clamav" log_dir
	log_dir="$root/log"
	[ ! -L "$root" ] && { [ ! -e "$root" ] || [ -d "$root" ]; } || return 1
	[ ! -L "$log_dir" ] && { [ ! -e "$log_dir" ] || [ -d "$log_dir" ]; } || return 1
	install -d -m 700 "$log_dir" || return 1
	[ ! -L "$log_dir/scan.log" ] && { [ ! -e "$log_dir/scan.log" ] || [ -f "$log_dir/scan.log" ]; } || return 1
	: > "$log_dir/scan.log" || return 1
	chmod 600 "$log_dir/scan.log" || return 1
}

clamav_freshclam() {
	echo -e "${gl_kjlan}正在更新病毒库...${gl_bai}"
	docker run --rm \
		--name clamav \
		--mount source=clam_db,target=/var/lib/clamav \
		clamav/clamav-debian:latest \
		freshclam
}

kpanel_virus_scan_update_db() {
	docker volume create clam_db >/dev/null || return 1
	docker run --rm \
		--name "kpanel-clamav-update-$$" \
		--mount source=clam_db,target=/var/lib/clamav,volume-nocopy \
		--security-opt no-new-privileges \
		--cap-drop ALL \
		--cap-add SETUID \
		--cap-add SETGID \
		--pids-limit 256 \
		--tmpfs /var/log/clamav:rw,noexec,nosuid,nodev,size=16m,mode=0750 \
		--entrypoint freshclam \
		clamav/clamav-debian:latest \
		--user root
}

kpanel_virus_scan_valid_path() {
	local path="$1"
	[[ "$path" == /* ]] || return 1
	[[ "$path" != *','* && "$path" != *[[:cntrl:]]* ]] || return 1
	if [ "$path" != / ]; then
		[[ "$path" != */ && "$path" != *'//'* && "$path" != *'/./'* && "$path" != *'/../'* && "$path" != */. && "$path" != */.. ]] || return 1
	fi
	[ -d "$path" ]
}

kpanel_virus_scan_run() {
	local mode="$1" rc status index=0 path
	shift
	local -a paths=() mounts=() targets=()
	local -A seen_paths=()
	case "$mode" in
		full) [ "$#" -eq 0 ] || return 2; paths=(/) ;;
		important) [ "$#" -eq 0 ] || return 2; paths=(/etc /var /usr /home /root) ;;
		custom) [ "$#" -ge 1 ] && [ "$#" -le 8 ] || return 2; paths=("$@") ;;
		*) return 2 ;;
	esac
	for path in "${paths[@]}"; do
		kpanel_virus_scan_valid_path "$path" || return 2
		[ -z "${seen_paths[$path]:-}" ] || return 2
		seen_paths["$path"]=1
		mounts+=(--mount "type=bind,source=$path,target=/mnt/scan/$index,readonly")
		targets+=("/mnt/scan/$index")
		index=$((index + 1))
	done
	kpanel_virus_scan_prepare_log || return 1
	docker volume create clam_db >/dev/null || return 1
	docker run --rm \
		--name "kpanel-clamav-scan-$$" \
		--network none \
		--read-only \
		--security-opt no-new-privileges \
		--cap-drop ALL \
		--pids-limit 256 \
		--mount source=clam_db,target=/var/lib/clamav,readonly \
		"${mounts[@]}" \
		--mount type=bind,source=/home/docker/clamav/log,target=/var/log/clamav \
		--tmpfs /tmp:rw,noexec,nosuid,nodev,size=64m \
		--entrypoint clamscan \
		clamav/clamav-debian:latest \
		-r --infected --log=/var/log/clamav/scan.log "${targets[@]}"
	rc=$?
	case "$rc" in
		0) status=clean ;;
		1) status=infected ;;
		*) kpanel_virus_scan_emit failed "$mode"; return "$rc" ;;
	esac
	kpanel_virus_scan_emit "$status" "$mode"
}

kpanel_virus_scan_dispatch() {
	local action="${1:-probe}" lock_file
	shift || true
	[ "${KJ_VIRUS_SCAN_NONINTERACTIVE:-}" = "1" ] || { echo "KPanel virus-scan 协议环境未启用" >&2; return 2; }
	[ "$EUID" -eq 0 ] || { echo "KPanel virus-scan 协议必须以 root 运行" >&2; return 1; }
	[ "$(uname -s)" = Linux ] || { echo "KPanel virus-scan 协议仅支持 Linux" >&2; return 1; }
	command -v docker >/dev/null 2>&1 || { echo "Docker 不可用" >&2; return 1; }
	case "$action" in
		probe) [ "$#" -eq 0 ] || return 2; kpanel_virus_scan_emit ready; return 0 ;;
		update-db) [ "$#" -eq 0 ] || return 2 ;;
		scan) [ "$#" -ge 1 ] || return 2 ;;
		*) echo "用法: k kpanel virus-scan <probe|update-db|scan mode [paths...]>" >&2; return 2 ;;
	esac
	lock_file="/var/lock/kejilion-virus-scan.lock"
	install -d -m 755 /var/lock || return 1
	[ ! -L "$lock_file" ] || return 1
	exec 9>"$lock_file" || return 1
	flock -w 5 9 || { echo "病毒扫描任务正在运行" >&2; return 2; }
	if [ "$action" = update-db ]; then
		if kpanel_virus_scan_update_db; then kpanel_virus_scan_emit updated; else kpanel_virus_scan_emit failed; return 1; fi
	else
		kpanel_virus_scan_run "$@"
	fi
}

clamav_scan() {
	if [ $# -eq 0 ]; then
		echo "请指定要扫描的目录。"
		return
	fi

	echo -e "${gl_kjlan}正在扫描目录$@... ${gl_bai}"

	# 构建 mount 参数
	local MOUNT_PARAMS=""
	for dir in "$@"; do
		MOUNT_PARAMS+="--mount type=bind,source=${dir},target=/mnt/host${dir} "
	done

	# 构建 clamscan 命令参数
	local SCAN_PARAMS=""
	for dir in "$@"; do
		SCAN_PARAMS+="/mnt/host${dir} "
	done

	mkdir -p /home/docker/clamav/log/ > /dev/null 2>&1
	> /home/docker/clamav/log/scan.log > /dev/null 2>&1

	# 执行 Docker 命令
	docker run --rm \
		--name clamav \
		--mount source=clam_db,target=/var/lib/clamav \
		$MOUNT_PARAMS \
		-v /home/docker/clamav/log/:/var/log/clamav/ \
		clamav/clamav-debian:latest \
		clamscan -r --log=/var/log/clamav/scan.log $SCAN_PARAMS

	echo -e "${gl_lv}$@ 扫描完成，病毒报告存放在${gl_huang}/home/docker/clamav/log/scan.log${gl_bai}"
	echo -e "${gl_lv}如果有病毒请在${gl_huang}scan.log${gl_lv}文件中搜索FOUND关键字确认病毒位置 ${gl_bai}"

}

clamav() {
		  root_use
		  send_stats "病毒扫描管理"
		  while true; do
				clear
				echo "clamav病毒扫描工具"
				echo "视频介绍: https://www.bilibili.com/video/BV1TqvZe4EQm?t=0.1"
				echo "------------------------"
				echo "是一个开源的防病毒软件工具，主要用于检测和删除各种类型的恶意软件。"
				echo "包括病毒、特洛伊木马、间谍软件、恶意脚本和其他有害软件。"
				echo "------------------------"
				echo -e "${gl_lv}1. 全盘扫描 ${gl_bai}             ${gl_huang}2. 重要目录扫描 ${gl_bai}            ${gl_kjlan} 3. 自定义目录扫描 ${gl_bai}"
				echo "------------------------"
				echo "0. 返回上一级选单"
				echo "------------------------"
				read -e -p "请输入你的选择: " sub_choice
				case $sub_choice in
					1)
					  send_stats "全盘扫描"
					  install_docker
					  docker volume create clam_db > /dev/null 2>&1
					  clamav_freshclam
					  clamav_scan /
					  break_end

						;;
					2)
					  send_stats "重要目录扫描"
					  install_docker
					  docker volume create clam_db > /dev/null 2>&1
					  clamav_freshclam
					  clamav_scan /etc /var /usr /home /root
					  break_end
						;;
					3)
					  send_stats "自定义目录扫描"
					  read -e -p "请输入要扫描的目录，用空格分隔（例如：/etc /var /usr /home /root）: " directories
					  install_docker
					  clamav_freshclam
					  clamav_scan $directories
					  break_end
						;;
					*)
					  break  # 跳出循环，退出菜单
						;;
				esac
		  done

}
