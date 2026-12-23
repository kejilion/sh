#!/bin/bash
# kejilion.sh module: kpanel_netops
kj_require kpanel_common || return 1

kpanel_network_operations_script_file() {
	printf '%s\n' "/root/Limiting_Shut_down.sh"
}

kpanel_network_operations_net_dev_file() {
	printf '%s\n' "/proc/net/dev"
}

kpanel_network_operations_emit() {
	local status="$1"
	local version="${2:-}"
	local backup="${3:-}"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || version="$(kpanel_system_resource_zero_version)"
	printf 'KPANEL_NETWORK_OPERATIONS_STATUS=%s\n' "$status"
	printf 'KPANEL_NETWORK_OPERATIONS_VERSION=%s\n' "$version"
	[ -z "$backup" ] || printf 'KPANEL_NETWORK_OPERATIONS_BACKUP=%s\n' "$backup"
}

kpanel_network_operations_error() {
	printf '错误: %s\n' "$1" >&2
}

kpanel_network_operations_require() {
	local needs_root="$1"
	shift
	[ "${KJ_NETWORK_OPERATIONS_NONINTERACTIVE:-}" = "1" ] || {
		kpanel_network_operations_error "KPanel network-operations 协议环境未启用"
		kpanel_network_operations_emit failed
		return 2
	}
	[[ ${OSTYPE:-} == linux* ]] || [ "$(uname -s 2>/dev/null)" = "Linux" ] || {
		kpanel_network_operations_error "KPanel network-operations 协议仅支持 Linux"
		kpanel_network_operations_emit failed
		return 2
	}
	if [ "$needs_root" = true ] && (( EUID != 0 )); then
		kpanel_network_operations_error "限流关机管理必须以 root 运行"
		kpanel_network_operations_emit failed
		return 2
	fi
	for command_name in "$@"; do
		command -v "$command_name" >/dev/null 2>&1 || {
			kpanel_network_operations_error "缺少必要命令: $command_name"
			kpanel_network_operations_emit failed
			return 2
		}
	done
}

kpanel_network_operations_port_usage() {
	local temporary total truncated=false version encoded ports
	kpanel_network_operations_require false ss awk wc sha256sum mktemp || return $?
	[ "$#" -eq 0 ] || {
		kpanel_network_operations_error "port-usage list 不接受额外参数"
		kpanel_network_operations_emit failed
		return 2
	}
	temporary="$(mktemp /tmp/kejilion-network-ports.XXXXXX)" || {
		kpanel_network_operations_error "无法创建端口占用快照"
		kpanel_network_operations_emit failed
		return 1
	}
	if ! LC_ALL=C ss -H -lntup > "$temporary" 2>/dev/null; then
		rm -f -- "$temporary"
		kpanel_network_operations_error "无法读取监听端口"
		kpanel_network_operations_emit failed
		return 1
	fi
	# 单次扫描校验协议上限、统计总行数并按字节批量编码前 512 行，完整快照用于版本校验。
	if ! version=$(sha256sum < "$temporary") || ! [[ ${version%% *} =~ ^[0-9a-f]{64}$ ]]; then
		rm -f -- "$temporary"
		kpanel_network_operations_error "无法编码端口占用快照"
		kpanel_network_operations_emit failed
		return 1
	fi
	if ! encoded=$(LC_ALL=C awk '
		BEGIN {
			for (i = 1; i < 256; i++) hex[sprintf("%c", i)] = sprintf("%02x", i)
			bytes = 0
		}
		{
			if (NR > 4096 || !length || length > 4096 || /\r/) { bad = 1; exit 1 }
			bytes += length + (NR > 1 ? 1 : 0)
			if (bytes > 4194304) { bad = 1; exit 1 }
			if (NR <= 512) {
				line = "KPANEL_NETWORK_OPERATIONS_PORT_HEX="
				for (i = 1; i <= length; i++) {
					c = substr($0, i, 1)
					if (!(c in hex)) { bad = 1; exit 1 }
					line = line hex[c]
				}
				out[NR] = line
			}
		}
		END {
			if (bad) exit 1
			print NR + 0
			limit = NR < 512 ? NR : 512
			for (k = 1; k <= limit; k++) print out[k]
		}' "$temporary"); then
		rm -f -- "$temporary"
		kpanel_network_operations_error "端口占用结果无效或超过协议上限"
		kpanel_network_operations_emit failed
		return 1
	fi
	rm -f -- "$temporary"
	total="${encoded%%$'\n'*}"
	if [[ $encoded == *$'\n'* ]]; then
		ports="${encoded#*$'\n'}"
	else
		ports=""
	fi
	[ "$total" -le 512 ] || truncated=true
	kpanel_network_operations_emit ok "${version%% *}"
	printf 'KPANEL_NETWORK_OPERATIONS_TOTAL=%s\n' "$total"
	printf 'KPANEL_NETWORK_OPERATIONS_TRUNCATED=%s\n' "$truncated"
	[ -z "$ports" ] || printf '%s\n' "$ports"
}

kpanel_network_operations_traffic_bytes() {
	local path
	path="$(kpanel_network_operations_net_dev_file)"
	[ -f "$path" ] && [ ! -L "$path" ] || return 1
	awk '
		BEGIN { rx = 0; tx = 0 }
		$1 ~ /^(eth|ens|enp|eno)[0-9]+:/ { rx += $2; tx += $10 }
		END { printf "%.0f %.0f\n", rx, tx }
	' "$path"
}

kpanel_network_operations_script_safe() {
	local path="$1" uid expected_uid mode
	[ -f "$path" ] && [ ! -L "$path" ] || return 1
	kpanel_system_resource_file_within_bounds "$path" 65536 256 || return 1
	uid="$(stat -c '%u' "$path" 2>/dev/null)" || return 1
	expected_uid="$(kpanel_system_resource_lock_owner_uid)" || return 1
	[ "$uid" = "$expected_uid" ] || return 1
	mode="$(stat -c '%a' "$path" 2>/dev/null)" || return 1
	[[ "$mode" =~ ^[0-7]{3,4}$ ]] && [ "$((8#$mode & 0022))" -eq 0 ]
}

kpanel_network_operations_cron_relevant() {
	local source="$1"
	awk '
		$0 == "# kejilion traffic shutdown start" { managed = 1; print; next }
		managed { print; if ($0 == "# kejilion traffic shutdown end") managed = 0; next }
		$0 == "* * * * * ~/Limiting_Shut_down.sh" ||
		$0 == "* * * * * /root/Limiting_Shut_down.sh" { print }
	' "$source"
}

kpanel_network_operations_traffic_version() {
	local script_path cron_path canonical version
	script_path="$(kpanel_network_operations_script_file)"
	[ ! -L "$script_path" ] || return 1
	cron_path="$(mktemp /tmp/kejilion-network-traffic-cron.XXXXXX)" || return 1
	canonical="$(mktemp /tmp/kejilion-network-traffic-version.XXXXXX)" || {
		rm -f -- "$cron_path"
		return 1
	}
	if ! kpanel_system_resource_cron_capture "$cron_path"; then
		rm -f -- "$cron_path" "$canonical"
		return 1
	fi
	if [ -e "$script_path" ]; then
		kpanel_network_operations_script_safe "$script_path" || {
			rm -f -- "$cron_path" "$canonical"
			return 1
		}
		printf 'script=present\n' > "$canonical"
		sha256sum -- "$script_path" >> "$canonical" || {
			rm -f -- "$cron_path" "$canonical"
			return 1
		}
	else
		printf 'script=absent\n' > "$canonical"
	fi
	printf 'cron:\n' >> "$canonical"
	kpanel_network_operations_cron_relevant "$cron_path" >> "$canonical" || {
		rm -f -- "$cron_path" "$canonical"
		return 1
	}
	version="$(sha256sum -- "$canonical" 2>/dev/null | awk '{print $1}')"
	rm -f -- "$cron_path" "$canonical"
	[[ "$version" =~ ^[0-9a-f]{64}$ ]] || return 1
	printf '%s\n' "$version"
}

kpanel_network_operations_parse_script() {
	local path="$1" rx tx
	grep -Fqx '# KEJILION_TRAFFIC_SHUTDOWN_MANAGED_V1' "$path" || return 1
	rx="$(sed -n 's/^rx_threshold_gb=\([0-9][0-9]*\)$/\1/p' "$path")"
	tx="$(sed -n 's/^tx_threshold_gb=\([0-9][0-9]*\)$/\1/p' "$path")"
	[[ "$rx" =~ ^[0-9]+$ ]] && [[ "$tx" =~ ^[0-9]+$ ]] || return 1
	[ "$(printf '%s\n' "$rx" | wc -l)" -eq 1 ] && [ "$(printf '%s\n' "$tx" | wc -l)" -eq 1 ] || return 1
	KPANEL_NETWORK_TRAFFIC_RX="$rx"
	KPANEL_NETWORK_TRAFFIC_TX="$tx"
}

kpanel_network_operations_traffic_status() {
	local script_path cron_path version bytes rx_bytes tx_bytes enabled=false health=disabled
	local rx_threshold=0 tx_threshold=0 reset_day=0 invocation_count reset_line_count start_count end_count expected_script
	kpanel_network_operations_require false awk crontab grep sed sha256sum stat wc mktemp cmp || return $?
	[ "$#" -eq 0 ] || {
		kpanel_network_operations_error "traffic-shutdown status 不接受额外参数"
		kpanel_network_operations_emit failed
		return 2
	}
	script_path="$(kpanel_network_operations_script_file)"
	cron_path="$(mktemp /tmp/kejilion-network-traffic-status.XXXXXX)" || {
		kpanel_network_operations_emit failed
		return 1
	}
	if ! kpanel_system_resource_cron_capture "$cron_path"; then
		rm -f -- "$cron_path"
		kpanel_network_operations_error "无法读取 root crontab"
		kpanel_network_operations_emit failed
		return 1
	fi
	version="$(kpanel_network_operations_traffic_version)" || {
		rm -f -- "$cron_path"
		kpanel_network_operations_error "限流关机配置不安全或无法计算版本"
		kpanel_network_operations_emit failed
		return 1
	}
	bytes="$(kpanel_network_operations_traffic_bytes)" || {
		rm -f -- "$cron_path"
		kpanel_network_operations_error "无法读取累计网络流量"
		kpanel_network_operations_emit failed "$version"
		return 1
	}
	read -r rx_bytes tx_bytes <<< "$bytes"
	if [ -e "$script_path" ]; then
		enabled=true
		if kpanel_network_operations_script_safe "$script_path" &&
			kpanel_network_operations_parse_script "$script_path"; then
			rx_threshold="$KPANEL_NETWORK_TRAFFIC_RX"
			tx_threshold="$KPANEL_NETWORK_TRAFFIC_TX"
			expected_script="$(mktemp /tmp/kejilion-network-traffic-expected.XXXXXX)" || {
				rm -f -- "$cron_path"
				kpanel_network_operations_emit failed "$version"
				return 1
			}
			if ! kpanel_network_operations_build_script "$expected_script" "$rx_threshold" "$tx_threshold" ||
				! cmp -s -- "$expected_script" "$script_path"; then
				rx_threshold=0
				tx_threshold=0
			fi
			rm -f -- "$expected_script"
		fi
	fi
	start_count="$(grep -Fxc '# kejilion traffic shutdown start' "$cron_path")"
	end_count="$(grep -Fxc '# kejilion traffic shutdown end' "$cron_path")"
	invocation_count="$(grep -Fxc "* * * * * $script_path" "$cron_path")"
	reset_line_count="$(sed -n '/^# kejilion traffic shutdown start$/,/^# kejilion traffic shutdown end$/p' "$cron_path" | grep -Ec '^0 1 ([1-9]|[12][0-9]|3[01]) \* \* reboot$')"
	if [ "$enabled" = true ] && [ "$rx_threshold" -gt 0 ] && [ "$tx_threshold" -gt 0 ] &&
		[ "$start_count" -eq 1 ] && [ "$end_count" -eq 1 ] && [ "$invocation_count" -eq 1 ] && [ "$reset_line_count" -eq 1 ]; then
		reset_day="$(sed -n '/^# kejilion traffic shutdown start$/,/^# kejilion traffic shutdown end$/s/^0 1 \([0-9][0-9]*\) \* \* reboot$/\1/p' "$cron_path")"
		if [[ "$reset_day" =~ ^([1-9]|[12][0-9]|3[01])$ ]]; then
			health=ready
		else
			health=inconsistent
		fi
	elif [ "$enabled" = false ] && [ "$start_count" -eq 0 ] && [ "$end_count" -eq 0 ] && [ "$invocation_count" -eq 0 ]; then
		health=disabled
	else
		health=inconsistent
	fi
	rm -f -- "$cron_path"
	kpanel_network_operations_emit ok "$version"
	printf 'KPANEL_NETWORK_OPERATIONS_ENABLED=%s\n' "$enabled"
	printf 'KPANEL_NETWORK_OPERATIONS_HEALTH=%s\n' "$health"
	printf 'KPANEL_NETWORK_OPERATIONS_RX_BYTES=%s\n' "$rx_bytes"
	printf 'KPANEL_NETWORK_OPERATIONS_TX_BYTES=%s\n' "$tx_bytes"
	printf 'KPANEL_NETWORK_OPERATIONS_RX_THRESHOLD_GIB=%s\n' "$rx_threshold"
	printf 'KPANEL_NETWORK_OPERATIONS_TX_THRESHOLD_GIB=%s\n' "$tx_threshold"
	printf 'KPANEL_NETWORK_OPERATIONS_RESET_DAY=%s\n' "$reset_day"
}

kpanel_network_operations_valid_threshold() {
	[[ "$1" =~ ^[0-9]+$ ]] && [ "$1" != 0 ] && [ "$((10#$1))" -le 8388607 ]
}

kpanel_network_operations_build_script() {
	local target="$1" rx="$2" tx="$3"
	cat > "$target" <<EOF
#!/bin/bash
# KEJILION_TRAFFIC_SHUTDOWN_MANAGED_V1
set -u
PATH=/usr/sbin:/usr/bin:/sbin:/bin
rx_threshold_gb=$rx
tx_threshold_gb=$tx
read -r rx_bytes tx_bytes <<TRAFFIC
\$(awk 'BEGIN { rx = 0; tx = 0 } \$1 ~ /^(eth|ens|enp|eno)[0-9]+:/ { rx += \$2; tx += \$10 } END { printf "%.0f %.0f\\n", rx, tx }' /proc/net/dev)
TRAFFIC
rx_threshold_bytes=\$((rx_threshold_gb * 1024 * 1024 * 1024))
tx_threshold_bytes=\$((tx_threshold_gb * 1024 * 1024 * 1024))
if [ "\$rx_bytes" -ge "\$rx_threshold_bytes" ] || [ "\$tx_bytes" -ge "\$tx_threshold_bytes" ]; then
	shutdown -h now
fi
EOF
}

kpanel_network_operations_build_cron() {
	local source="$1" target="$2" action="$3" script_path="$4" reset_day="$5"
	awk '
		$0 == "# kejilion traffic shutdown start" { managed = 1; next }
		managed && $0 == "# kejilion traffic shutdown end" { managed = 0; next }
		managed { next }
		$0 == "* * * * * ~/Limiting_Shut_down.sh" { next }
		$0 == "* * * * * /root/Limiting_Shut_down.sh" { next }
		{ print }
	' "$source" > "$target" || return 1
	if [ "$action" = enable ]; then
		{
			printf '%s\n' '# kejilion traffic shutdown start'
			printf '* * * * * %s\n' "$script_path"
			printf '0 1 %s * * reboot\n' "$reset_day"
			printf '%s\n' '# kejilion traffic shutdown end'
		} >> "$target" || return 1
	fi
	kpanel_system_resource_file_within_bounds "$target" 262144 512
}

kpanel_network_operations_restore_traffic() {
	local snapshot="$1" script_path="$2" script_existed="$3" cron_existed="$4" verify version="$5"
	if [ "$script_existed" = true ]; then
		cp -p -- "$snapshot/script" "$script_path" >/dev/null 2>&1 || return 1
	else
		rm -f -- "$script_path" >/dev/null 2>&1 || return 1
	fi
	verify="$snapshot/cron.verify"
	kpanel_system_resource_cron_restore "$snapshot/crontab" "$cron_existed" "$verify" || return 1
	[ "$(kpanel_network_operations_traffic_version 2>/dev/null)" = "$version" ]
}

kpanel_network_operations_traffic_failure() {
	local snapshot="$1" script_path="$2" script_existed="$3" cron_existed="$4" original_version="$5" message="$6"
	local version recovery_path
	kpanel_network_operations_error "$message"
	if kpanel_network_operations_restore_traffic "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$original_version"; then
		version="$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
		rm -rf -- "$snapshot"
		kpanel_network_operations_emit failed "$version"
		return 1
	else
		version="$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
		if recovery_path="$(kpanel_system_resource_persist_recovery_snapshot "$snapshot" traffic-shutdown)"; then
			kpanel_network_operations_emit rollback-failed "$version" "$recovery_path"
		else
			kpanel_network_operations_emit rollback-failed "$version"
		fi
		return 1
	fi
}

kpanel_network_operations_traffic_action() {
	local action="$1" expected="${2:-}" rx="${3:-}" tx="${4:-}" reset_day="${5:-}"
	local script_path current_version snapshot cron_existed script_existed=false
	local desired_script desired_cron install_temp final_version
	case "$action" in
		enable)
			[ "$#" -eq 5 ] && kpanel_system_resource_valid_version "$expected" &&
				kpanel_network_operations_valid_threshold "$rx" &&
				kpanel_network_operations_valid_threshold "$tx" &&
				[[ "$reset_day" =~ ^([1-9]|[12][0-9]|3[01])$ ]] || {
				kpanel_network_operations_error "enable 需要 expectedVersion、正整数 GiB 阈值和 1-31 重置日"
				kpanel_network_operations_emit failed "$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
				return 2
			}
			;;
		disable)
			[ "$#" -eq 2 ] && kpanel_system_resource_valid_version "$expected" || {
				kpanel_network_operations_error "disable 只需要 expectedVersion"
				kpanel_network_operations_emit failed "$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
				return 2
			}
			;;
		*)
			kpanel_network_operations_error "不支持的 traffic-shutdown 动作"
			kpanel_network_operations_emit failed
			return 2
			;;
	esac
	script_path="$(kpanel_network_operations_script_file)"
	[ ! -L "$script_path" ] || {
		kpanel_network_operations_error "限流关机脚本不能是符号链接"
		kpanel_network_operations_emit failed
		return 1
	}
	current_version="$(kpanel_network_operations_traffic_version)" || {
		kpanel_network_operations_error "无法读取当前限流关机配置"
		kpanel_network_operations_emit failed
		return 1
	}
	if [ "$current_version" != "$expected" ]; then
		kpanel_network_operations_error "资源版本已变化，请刷新后重试"
		kpanel_network_operations_emit conflict "$current_version"
		return 2
	fi
	snapshot="$(kpanel_system_resource_tempdir traffic-shutdown)" || {
		kpanel_network_operations_emit failed "$current_version"
		return 1
	}
	if [ -e "$script_path" ]; then
		kpanel_network_operations_script_safe "$script_path" || {
			rm -rf -- "$snapshot"
			kpanel_network_operations_emit failed "$current_version"
			return 1
		}
		cp -p -- "$script_path" "$snapshot/script" || {
			rm -rf -- "$snapshot"
			kpanel_network_operations_emit failed "$current_version"
			return 1
		}
		script_existed=true
	fi
	kpanel_system_resource_cron_capture "$snapshot/crontab" || {
		rm -rf -- "$snapshot"
		kpanel_network_operations_emit failed "$current_version"
		return 1
	}
	cron_existed="$KPANEL_SYSTEM_RESOURCE_CRON_EXISTED"
	printf '%s\n' "$script_existed" > "$snapshot/script.existed"
	printf '%s\n' "$cron_existed" > "$snapshot/cron.existed"
	desired_script="$snapshot/script.desired"
	desired_cron="$snapshot/cron.desired"
	if [ "$action" = enable ]; then
		kpanel_network_operations_build_script "$desired_script" "$rx" "$tx" || {
			kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法生成限流关机脚本"
			return $?
		}
	fi
	kpanel_network_operations_build_cron "$snapshot/crontab" "$desired_cron" "$action" "$script_path" "$reset_day" || {
		kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法生成限流关机 crontab"
		return $?
	}
	if { [ "$action" = enable ] && [ "$script_existed" = true ] &&
		cmp -s -- "$desired_script" "$script_path" && cmp -s -- "$desired_cron" "$snapshot/crontab"; } ||
		{ [ "$action" = disable ] && [ "$script_existed" = false ] && cmp -s -- "$desired_cron" "$snapshot/crontab"; }; then
		rm -rf -- "$snapshot"
		kpanel_network_operations_emit unchanged "$current_version"
		return 0
	fi
	if [ "$action" = enable ]; then
		install_temp="$(mktemp "$(dirname -- "$script_path")/.Limiting_Shut_down.sh.XXXXXX")" || {
			kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法创建限流关机临时文件"
			return $?
		}
		if ! cp -- "$desired_script" "$install_temp" || ! chown 0:0 "$install_temp" 2>/dev/null ||
			! chmod 700 "$install_temp" || ! mv -f -- "$install_temp" "$script_path"; then
			rm -f -- "$install_temp"
			kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法原子安装限流关机脚本"
			return $?
		fi
	else
		rm -f -- "$script_path" || {
			kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法删除限流关机脚本"
			return $?
		}
	fi
	if ! crontab "$desired_cron"; then
		kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "无法安装限流关机 crontab"
		return $?
	fi
	final_version="$(kpanel_network_operations_traffic_version)" || {
		kpanel_network_operations_traffic_failure "$snapshot" "$script_path" "$script_existed" "$cron_existed" "$current_version" "限流关机配置回读失败"
		return $?
	}
	if [ "$final_version" = "$current_version" ]; then
		rm -rf -- "$snapshot"
		kpanel_network_operations_emit unchanged "$final_version"
	else
		rm -rf -- "$snapshot"
		kpanel_network_operations_emit applied "$final_version"
	fi
}

kpanel_network_operations_traffic_run_locked() (
	local action="$1" lock_file
	shift
	lock_file="$(kpanel_system_resource_prepare_lock_file)" || {
		kpanel_network_operations_error "network-operations 锁路径不安全或无法创建"
		kpanel_network_operations_emit failed "$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
		return 1
	}
	exec 9<>"$lock_file" || return 1
	kpanel_system_resource_lock_path_secure "$lock_file" file 600 || return 1
	if ! flock -w 5 -x 9 >/dev/null 2>&1; then
		kpanel_network_operations_error "network-operations 写锁等待超时"
		kpanel_network_operations_emit conflict "$(kpanel_network_operations_traffic_version 2>/dev/null || true)"
		return 2
	fi
	kpanel_network_operations_traffic_action "$action" "$@"
)

kpanel_network_operations_dispatch() {
	local resource="${1:-}" action="${2:-}"
	[ "$#" -ge 2 ] || {
		kpanel_network_operations_error "用法: kpanel network-operations <port-usage|traffic-shutdown> <action> ..."
		kpanel_network_operations_emit failed
		return 2
	}
	shift 2
	case "$resource:$action" in
		port-usage:list) kpanel_network_operations_port_usage "$@" ;;
		traffic-shutdown:status)
			kpanel_network_operations_traffic_status "$@"
			;;
		traffic-shutdown:enable|traffic-shutdown:disable)
			kpanel_network_operations_require true awk crontab grep sed sha256sum stat wc mktemp flock cmp cp mv chmod chown || return $?
			kpanel_network_operations_traffic_run_locked "$action" "$@"
			;;
		*)
			kpanel_network_operations_error "不支持的 network-operations 资源或动作"
			kpanel_network_operations_emit failed
			return 2
			;;
	esac
}
