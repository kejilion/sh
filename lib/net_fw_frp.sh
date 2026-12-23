#!/bin/bash
# kejilion.sh module: net_fw_frp
kj_require core || return 1

ip6tables_available() {
	command -v ip6tables >/dev/null 2>&1 && ip6tables -L >/dev/null 2>&1
}

save_iptables_rules() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system save_iptables_rules "$@"; return $?
	fi
	mkdir -p /etc/iptables
	local rules_temp rules6_temp
	rules_temp=$(mktemp /etc/iptables/.rules.v4.XXXXXX) || return 1
	ip6tables_available && rules6_temp=$(mktemp /etc/iptables/.rules.v6.XXXXXX)
	if ! iptables-save > "$rules_temp" || ! mv -f -- "$rules_temp" /etc/iptables/rules.v4; then
		rm -f -- "$rules_temp" "$rules6_temp"
		return 1
	fi
	if [ -n "${rules6_temp:-}" ]; then
		if ! ip6tables-save > "$rules6_temp" || ! mv -f -- "$rules6_temp" /etc/iptables/rules.v6; then
			rm -f -- "$rules6_temp"
			return 1
		fi
	fi
	check_crontab_installed || return 1
	crontab -l | grep -v 'iptables-restore' | grep -v 'ip6tables-restore' | crontab - > /dev/null 2>&1 || return 1
	(crontab -l ; echo '@reboot iptables-restore < /etc/iptables/rules.v4') | crontab - > /dev/null 2>&1 || return 1
	if [ -n "${rules6_temp:-}" ]; then
		(crontab -l ; echo '@reboot ip6tables-restore < /etc/iptables/rules.v6') | crontab - > /dev/null 2>&1 || return 1
	fi

}

iptables_open() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system iptables_open "$@"; return $?
	fi
	install iptables || return 1
	save_iptables_rules || return 1
	iptables -P INPUT ACCEPT || return 1
	iptables -P FORWARD ACCEPT || return 1
	iptables -P OUTPUT ACCEPT || return 1
	iptables -F || return 1

	ip6tables -P INPUT ACCEPT || return 1
	ip6tables -P FORWARD ACCEPT || return 1
	ip6tables -P OUTPUT ACCEPT || return 1
	ip6tables -F || return 1

}

open_port() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system open_port "$@"; return $?
	fi
	local ports=($@)  # 将传入的参数转换为数组
	if [ ${#ports[@]} -eq 0 ]; then
		echo "请提供至少一个端口号"
		return 1
	fi

	install iptables || return 1
	local ipv6_ready=false
	ip6tables_available && ipv6_ready=true

	for port in "${ports[@]}"; do
		# 删除已存在的关闭规则
		iptables -D INPUT -p tcp --dport $port -j DROP 2>/dev/null
		iptables -D INPUT -p udp --dport $port -j DROP 2>/dev/null

		# 添加打开规则
		if ! iptables -C INPUT -p tcp --dport $port -j ACCEPT 2>/dev/null; then
			iptables -I INPUT 1 -p tcp --dport $port -j ACCEPT || return 1
		fi

		if ! iptables -C INPUT -p udp --dport $port -j ACCEPT 2>/dev/null; then
			iptables -I INPUT 1 -p udp --dport $port -j ACCEPT || return 1
			echo "已打开端口 $port"
		fi
	done

	if [ "$ipv6_ready" = true ]; then
		for port in "${ports[@]}"; do
			ip6tables -D INPUT -p tcp --dport $port -j DROP 2>/dev/null
			ip6tables -D INPUT -p udp --dport $port -j DROP 2>/dev/null

			if ! ip6tables -C INPUT -p tcp --dport $port -j ACCEPT 2>/dev/null; then
				ip6tables -I INPUT 1 -p tcp --dport $port -j ACCEPT || return 1
			fi

			if ! ip6tables -C INPUT -p udp --dport $port -j ACCEPT 2>/dev/null; then
				ip6tables -I INPUT 1 -p udp --dport $port -j ACCEPT || return 1
			fi
		done
	fi

	save_iptables_rules || return 1
	send_stats "已打开端口"
}

close_port() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system close_port "$@"; return $?
	fi
	local ports=($@)  # 将传入的参数转换为数组
	if [ ${#ports[@]} -eq 0 ]; then
		echo "请提供至少一个端口号"
		return 1
	fi

	install iptables || return 1
	local ipv6_ready=false
	ip6tables_available && ipv6_ready=true

	for port in "${ports[@]}"; do
		# 删除已存在的打开规则
		iptables -D INPUT -p tcp --dport $port -j ACCEPT 2>/dev/null
		iptables -D INPUT -p udp --dport $port -j ACCEPT 2>/dev/null

		# 添加关闭规则
		if ! iptables -C INPUT -p tcp --dport $port -j DROP 2>/dev/null; then
			iptables -I INPUT 1 -p tcp --dport $port -j DROP || return 1
		fi

		if ! iptables -C INPUT -p udp --dport $port -j DROP 2>/dev/null; then
			iptables -I INPUT 1 -p udp --dport $port -j DROP || return 1
			echo "已关闭端口 $port"
		fi
	done

	if [ "$ipv6_ready" = true ]; then
		for port in "${ports[@]}"; do
			ip6tables -D INPUT -p tcp --dport $port -j ACCEPT 2>/dev/null
			ip6tables -D INPUT -p udp --dport $port -j ACCEPT 2>/dev/null

			if ! ip6tables -C INPUT -p tcp --dport $port -j DROP 2>/dev/null; then
				ip6tables -I INPUT 1 -p tcp --dport $port -j DROP || return 1
			fi

			if ! ip6tables -C INPUT -p udp --dport $port -j DROP 2>/dev/null; then
				ip6tables -I INPUT 1 -p udp --dport $port -j DROP || return 1
			fi
		done

		# 删除已存在的规则（如果有）
		ip6tables -D INPUT -i lo -j ACCEPT 2>/dev/null
		ip6tables -D FORWARD -i lo -j ACCEPT 2>/dev/null

		# 插入新规则到第一条
		ip6tables -I INPUT 1 -i lo -j ACCEPT || return 1
		ip6tables -I FORWARD 1 -i lo -j ACCEPT || return 1
	fi

	# 删除已存在的规则（如果有）
	iptables -D INPUT -i lo -j ACCEPT 2>/dev/null
	iptables -D FORWARD -i lo -j ACCEPT 2>/dev/null

	# 插入新规则到第一条
	iptables -I INPUT 1 -i lo -j ACCEPT || return 1
	iptables -I FORWARD 1 -i lo -j ACCEPT || return 1

	save_iptables_rules || return 1
	send_stats "已关闭端口"
}

allow_ip() {
	local ips=($@)  # 将传入的参数转换为数组
	if [ ${#ips[@]} -eq 0 ]; then
		echo "请提供至少一个IP地址或IP段"
		return 1
	fi

	install iptables

	for ip in "${ips[@]}"; do
		# 删除已存在的阻止规则
		iptables -D INPUT -s $ip -j DROP 2>/dev/null

		# 添加允许规则
		if ! iptables -C INPUT -s $ip -j ACCEPT 2>/dev/null; then
			iptables -I INPUT 1 -s $ip -j ACCEPT
			echo "已放行IP $ip"
		fi
	done

	save_iptables_rules
	send_stats "已放行IP"
}

block_ip() {
	local ips=($@)  # 将传入的参数转换为数组
	if [ ${#ips[@]} -eq 0 ]; then
		echo "请提供至少一个IP地址或IP段"
		return 1
	fi

	install iptables

	for ip in "${ips[@]}"; do
		# 删除已存在的允许规则
		iptables -D INPUT -s $ip -j ACCEPT 2>/dev/null

		# 添加阻止规则
		if ! iptables -C INPUT -s $ip -j DROP 2>/dev/null; then
			iptables -I INPUT 1 -s $ip -j DROP
			echo "已阻止IP $ip"
		fi
	done

	save_iptables_rules
	send_stats "已阻止IP"
}

ddos_rule_add_once() {
	local chain="$1"
	shift
	if iptables -C "$chain" "$@" >/dev/null 2>&1; then
		return 0
	fi
	iptables -A "$chain" "$@"
}

ddos_rule_remove_all() {
	local chain="$1" status
	shift
	while true; do
		if iptables -C "$chain" "$@" >/dev/null 2>&1; then
			iptables -D "$chain" "$@" || return $?
		else
			status=$?
			[ "$status" -eq 1 ] && return 0
			return "$status"
		fi
	done
}

enable_ddos_defense() {
	# Ensure each fixed DDoS rule exists once, so enabling repairs partial state safely.
	ddos_rule_add_once DOCKER-USER -p tcp --syn -m limit --limit 500/s --limit-burst 100 -j ACCEPT || return $?
	ddos_rule_add_once DOCKER-USER -p tcp --syn -j DROP || return $?
	ddos_rule_add_once DOCKER-USER -p udp -m limit --limit 3000/s -j ACCEPT || return $?
	ddos_rule_add_once DOCKER-USER -p udp -j DROP || return $?
	ddos_rule_add_once INPUT -p tcp --syn -m limit --limit 500/s --limit-burst 100 -j ACCEPT || return $?
	ddos_rule_add_once INPUT -p tcp --syn -j DROP || return $?
	ddos_rule_add_once INPUT -p udp -m limit --limit 3000/s -j ACCEPT || return $?
	ddos_rule_add_once INPUT -p udp -j DROP || return $?

	send_stats "开启DDoS防御"
}

disable_ddos_defense() {
	# Remove all copies of the fixed rules, including duplicates from earlier enables.
	local chain
	for chain in DOCKER-USER INPUT; do
		ddos_rule_remove_all "$chain" -p tcp --syn -m limit --limit 500/s --limit-burst 100 -j ACCEPT || return $?
		ddos_rule_remove_all "$chain" -p tcp --syn -j DROP || return $?
		ddos_rule_remove_all "$chain" -p udp -m limit --limit 3000/s -j ACCEPT || return $?
		ddos_rule_remove_all "$chain" -p udp -j DROP || return $?
	done

	send_stats "关闭DDoS防御"
}

manage_country_rules() {
	local action="$1"
	shift  # 去掉第一个参数，剩下的全是国家代码

	install ipset

	for country_code in "$@"; do
		local ipset_name="${country_code,,}_block"
		local download_url="http://www.ipdeny.com/ipblocks/data/countries/${country_code,,}.zone"

		case "$action" in
			block)
				if ! ipset list "$ipset_name" &> /dev/null; then
					ipset create "$ipset_name" hash:net
				fi

				if ! wget -q "$download_url" -O "${country_code,,}.zone"; then
					echo "错误：下载 $country_code 的 IP 区域文件失败"
					continue
				fi

				while IFS= read -r ip; do
					ipset add "$ipset_name" "$ip" 2>/dev/null
				done < "${country_code,,}.zone"

				iptables -I INPUT -m set --match-set "$ipset_name" src -j DROP

				echo "已成功阻止 $country_code 的 IP 地址"
				rm "${country_code,,}.zone"
				;;

			allow)
				if ! ipset list "$ipset_name" &> /dev/null; then
					ipset create "$ipset_name" hash:net
				fi

				if ! wget -q "$download_url" -O "${country_code,,}.zone"; then
					echo "错误：下载 $country_code 的 IP 区域文件失败"
					continue
				fi

				ipset flush "$ipset_name"
				while IFS= read -r ip; do
					ipset add "$ipset_name" "$ip" 2>/dev/null
				done < "${country_code,,}.zone"


				iptables -P INPUT DROP
				iptables -A INPUT -m set --match-set "$ipset_name" src -j ACCEPT

				echo "已成功允许 $country_code 的 IP 地址"
				rm "${country_code,,}.zone"
				;;

			unblock)
				iptables -D INPUT -m set --match-set "$ipset_name" src -j DROP 2>/dev/null

				if ipset list "$ipset_name" &> /dev/null; then
					ipset destroy "$ipset_name"
				fi

				echo "已成功解除 $country_code 的 IP 地址限制"
				;;

			*)
				echo "用法: manage_country_rules {block|allow|unblock} <country_code...>"
				;;
		esac
	done
}

iptables_panel_ping_action() {
	local action="$1"
	local expected receipt status
	expected="$(kpanel_system_resource_firewall_version)" || {
		echo "无法读取当前防火墙状态" >&2
		return 1
	}
	if ! receipt="$(KJ_SYSTEM_RESOURCE_NONINTERACTIVE=1 kpanel_system_resource_dispatch firewall "$action" "$expected" 2>&1)"; then
		echo "防火墙 Ping 设置失败" >&2
		printf '%s\n' "$receipt" | sed '/^KPANEL_SYSTEM_RESOURCE_/d' >&2
		return 1
	fi
	status="$(printf '%s\n' "$receipt" | sed -n 's/^KPANEL_SYSTEM_RESOURCE_STATUS=//p' | tail -n 1)"
	case "$status" in
		applied|unchanged) return 0 ;;
		*)
			echo "防火墙 Ping 设置未完成" >&2
			printf '%s\n' "$receipt" | sed '/^KPANEL_SYSTEM_RESOURCE_/d' >&2
			return 1
			;;
	esac
}

iptables_panel() {
  root_use
  install iptables
  save_iptables_rules
  while true; do
		  clear
		  echo "高级防火墙管理"
		  send_stats "高级防火墙管理"
		  echo "------------------------"
		  iptables -L INPUT
		  echo ""
		  echo "防火墙管理"
		  echo "------------------------"
		  echo "1.  开放指定端口                 2.  关闭指定端口"
		  echo "3.  开放所有端口                 4.  关闭所有端口"
		  echo "------------------------"
		  echo "5.  IP白名单                  	 6.  IP黑名单"
		  echo "7.  清除指定IP"
		  echo "------------------------"
		  echo "11. 允许PING                  	 12. 禁止PING"
		  echo "------------------------"
		  echo "13. 启动DDOS防御                 14. 关闭DDOS防御"
		  echo "------------------------"
		  echo "15. 阻止指定国家IP               16. 仅允许指定国家IP"
		  echo "17. 解除指定国家IP限制"
		  echo "------------------------"
		  echo "0. 返回上一级选单"
		  echo "------------------------"
		  read -e -p "请输入你的选择: " sub_choice
		  case $sub_choice in
			  1)
				  read -e -p "请输入开放的端口号: " o_port
				  open_port $o_port
				  send_stats "开放指定端口"
				  ;;
			  2)
				  read -e -p "请输入关闭的端口号: " c_port
				  close_port $c_port
				  send_stats "关闭指定端口"
				  ;;
			  3)
				  # 开放所有端口
				  current_port=$(grep -E '^ *Port [0-9]+' /etc/ssh/sshd_config | awk '{print $2}')
				  iptables -F
				  iptables -X
				  iptables -P INPUT ACCEPT
				  iptables -P FORWARD ACCEPT
				  iptables -P OUTPUT ACCEPT
				  iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
				  iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
				  iptables -A INPUT -i lo -j ACCEPT
				  iptables -A FORWARD -i lo -j ACCEPT
				  iptables -A INPUT -p tcp --dport $current_port -j ACCEPT
				  iptables-save > /etc/iptables/rules.v4
				  if ip6tables_available; then
					  ip6tables -F
					  ip6tables -X
					  ip6tables -P INPUT ACCEPT
					  ip6tables -P FORWARD ACCEPT
					  ip6tables -P OUTPUT ACCEPT
					  ip6tables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
					  ip6tables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
					  ip6tables -A INPUT -i lo -j ACCEPT
					  ip6tables -A FORWARD -i lo -j ACCEPT
					  ip6tables -A INPUT -p tcp --dport $current_port -j ACCEPT
					  ip6tables-save > /etc/iptables/rules.v6
				  fi
				  save_iptables_rules
				  send_stats "开放所有端口"
				  ;;
			  4)
				  # 关闭所有端口
				  current_port=$(grep -E '^ *Port [0-9]+' /etc/ssh/sshd_config | awk '{print $2}')
				  iptables -F
				  iptables -X
				  iptables -P INPUT DROP
				  iptables -P FORWARD DROP
				  iptables -P OUTPUT ACCEPT
				  iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
				  iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
				  iptables -A INPUT -i lo -j ACCEPT
				  iptables -A FORWARD -i lo -j ACCEPT
				  iptables -A INPUT -p tcp --dport $current_port -j ACCEPT
				  iptables-save > /etc/iptables/rules.v4
				  if ip6tables_available; then
					  ip6tables -F
					  ip6tables -X
					  ip6tables -P INPUT DROP
					  ip6tables -P FORWARD DROP
					  ip6tables -P OUTPUT ACCEPT
					  ip6tables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
					  ip6tables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
					  ip6tables -A INPUT -i lo -j ACCEPT
					  ip6tables -A FORWARD -i lo -j ACCEPT
					  ip6tables -A INPUT -p tcp --dport $current_port -j ACCEPT
					  ip6tables-save > /etc/iptables/rules.v6
				  fi
				  save_iptables_rules
				  send_stats "关闭所有端口"
				  ;;

			  5)
				  # IP 白名单
				  read -e -p "请输入放行的IP或IP段: " o_ip
				  allow_ip $o_ip
				  ;;
			  6)
				  # IP 黑名单
				  read -e -p "请输入封锁的IP或IP段: " c_ip
				  block_ip $c_ip
				  ;;
			  7)
				  # 清除指定 IP
				  read -e -p "请输入清除的IP: " d_ip
				  iptables -D INPUT -s $d_ip -j ACCEPT 2>/dev/null
				  iptables -D INPUT -s $d_ip -j DROP 2>/dev/null
				  iptables-save > /etc/iptables/rules.v4
				  send_stats "清除指定IP"
				  ;;
			  11)
				  # 允许 PING
				  if iptables_panel_ping_action enable-ping; then
					  echo "已允许 Ping，规则已保存"
					  send_stats "允许PING"
				  fi
				  ;;
			  12)
				  # 通过与 KPanel 网页共用的持久化事务禁止 PING。
				  if iptables_panel_ping_action disable-ping; then
					  echo "已禁止 Ping，规则已保存"
					  send_stats "禁用PING"
				  fi
				  ;;
			  13)
				  enable_ddos_defense
				  ;;
			  14)
				  disable_ddos_defense
				  ;;

			  15)
				  read -e -p "请输入阻止的国家代码（多个国家代码可用空格隔开如 CN US JP）: " country_code
				  manage_country_rules block $country_code
				  send_stats "允许国家 $country_code 的IP"
				  ;;
			  16)
				  read -e -p "请输入允许的国家代码（多个国家代码可用空格隔开如 CN US JP）: " country_code
				  manage_country_rules allow $country_code
				  send_stats "阻止国家 $country_code 的IP"
				  ;;

			  17)
				  read -e -p "请输入清除的国家代码（多个国家代码可用空格隔开如 CN US JP）: " country_code
				  manage_country_rules unblock $country_code
				  send_stats "清除国家 $country_code 的IP"
				  ;;

			  *)
				  break  # 跳出循环，退出菜单
				  ;;
		  esac
  done

}

check_frp_app() {

if [ -d "/home/frp/" ]; then
	check_frp="${gl_lv}已安装${gl_bai}"
else
	check_frp="${gl_hui}未安装${gl_bai}"
fi

}

donlond_frp() {
  role="$1"
  config_file="/home/frp/${role}.toml"

  docker run -d \
	--name "$role" \
	--restart=always \
	--network host \
	-v "$config_file":"/frp/${role}.toml" \
	kjlion/frp:alpine \
	"/frp/${role}" -c "/frp/${role}.toml"

}

generate_frps_config() {

	send_stats "安装frp服务端"
	# 生成随机端口和凭证
	local bind_port=8055
	local dashboard_port=8056
	local token=$(openssl rand -hex 16)
	local dashboard_user="user_$(openssl rand -hex 4)"
	local dashboard_pwd=$(openssl rand -hex 8)

	mkdir -p /home/frp
	touch /home/frp/frps.toml
	cat <<EOF > /home/frp/frps.toml
[common]
bind_port = $bind_port
authentication_method = token
token = $token
dashboard_port = $dashboard_port
dashboard_user = $dashboard_user
dashboard_pwd = $dashboard_pwd
EOF

	donlond_frp frps

	# 输出生成的信息
	ip_address
	echo "------------------------"
	echo "客户端部署时需要用的参数"
	echo "服务IP: $ipv4_address"
	echo "token: $token"
	echo
	echo "FRP面板信息"
	echo "FRP面板地址: http://$ipv4_address:$dashboard_port"
	echo "FRP面板用户名: $dashboard_user"
	echo "FRP面板密码: $dashboard_pwd"
	echo

	open_port 8055 8056

}

get_frp_ports() {
	mapfile -t ports < <(ss -tulnape | grep frps | awk '{print $5}' | awk -F':' '{print $NF}' | sort -u)
}

frps_main_ports() {
	ip_address
	generate_access_urls
}

configure_frpc() {
	send_stats "安装frp客户端"
	read -e -p "请输入外网对接IP: " server_addr
	read -e -p "请输入外网对接token: " token
	echo

	mkdir -p /home/frp
	touch /home/frp/frpc.toml
	cat <<EOF > /home/frp/frpc.toml
[common]
server_addr = ${server_addr}
server_port = 8055
token = ${token}

EOF

	donlond_frp frpc

	open_port 8055

}

is_valid_port() {
	local port="$1"
	[[ "$port" =~ ^[0-9]+$ ]] && [ "$port" -ge 1 ] && [ "$port" -le 65535 ]
}

is_valid_service_name() {
	local name="$1"
	[[ "$name" =~ ^[A-Za-z0-9_-]+$ ]]
}

is_valid_domain() {
	local domain="$1"
	if [ -z "$domain" ]; then
		return 1
	fi
	if [[ "$domain" == http://* ]] || [[ "$domain" == https://* ]] || [[ "$domain" == *:* ]] || [[ "$domain" == */* ]]; then
		return 1
	fi
	[[ "$domain" =~ ^[A-Za-z0-9.-]+$ ]] && [[ "$domain" == *.* ]]
}

remote_port_exists() {
	local protocol="$1"
	local port="$2"
	[ ! -f /home/frp/frpc.toml ] && return 1
	awk -v proto="$protocol" -v port="$port" '
		BEGIN { in_section=0; current_type=""; current_remote="" }
		/^\[.*\]$/ {
			if (in_section && current_type == proto && current_remote == port) exit 0
			in_section=1
			current_type=""
			current_remote=""
			next
		}
		/^type = / {
			gsub(/[" ]/, "", $3)
			current_type=$3
		}
		/^remote_port = / {
			gsub(/[" ]/, "", $3)
			current_remote=$3
		}
		END {
			if (in_section && current_type == proto && current_remote == port) exit 0
			exit 1
		}
	' /home/frp/frpc.toml
}

add_forwarding_service() {
	send_stats "添加frp内网服务"

	while true; do
		read -e -p "请输入服务名称: " service_name
		service_name=$(echo "$service_name" | xargs)
		if [ -z "$service_name" ]; then
			echo "添加失败：服务名称不能为空，请重新输入。"
			continue
		fi
		if ! is_valid_service_name "$service_name"; then
			echo "添加失败：服务名称仅允许字母、数字、下划线和中划线，请重新输入。"
			continue
		fi
		if [ -f /home/frp/frpc.toml ] && grep -qE "^\[$service_name\]$" /home/frp/frpc.toml; then
			echo "添加失败：服务名称 $service_name 已存在，请重新输入其他名称。"
			continue
		fi
		break
	done

	while true; do
		read -e -p "请输入转发类型 (tcp/udp/http/https) [回车默认tcp]: " service_type
		service_type=${service_type:-tcp}
		service_type=$(echo "$service_type" | tr '[:upper:]' '[:lower:]' | xargs)
		case "$service_type" in
			tcp|udp|http|https) break ;;
			*) echo "添加失败：转发类型仅支持 tcp/udp/http/https，请重新输入。" ;;
		esac
	done

	read -e -p "请输入内网IP [回车默认127.0.0.1]: " local_ip
	local_ip=${local_ip:-127.0.0.1}
	local_ip=$(echo "$local_ip" | xargs)

	while true; do
		read -e -p "请输入内网端口: " local_port
		local_port=$(echo "$local_port" | xargs)
		if ! is_valid_port "$local_port"; then
			echo "添加失败：内网端口必须是 1-65535 的数字，请重新输入。"
			continue
		fi
		break
	done

	case "$service_type" in
		tcp|udp)
			while true; do
				read -e -p "请输入外网端口: " remote_port
				remote_port=$(echo "$remote_port" | xargs)
				if ! is_valid_port "$remote_port"; then
					echo "添加失败：外网端口必须是 1-65535 的数字，请重新输入。"
					continue
				fi
				if remote_port_exists "$service_type" "$remote_port"; then
					echo "添加失败：$service_type 端口 $remote_port 已存在，请重新输入其他外网端口。"
					continue
				fi
				break
			done
			cp -f /home/frp/frpc.toml /home/frp/frpc.toml.bak 2>/dev/null || true
			cat <<EOF >> /home/frp/frpc.toml
[$service_name]
type = ${service_type}
local_ip = ${local_ip}
local_port = ${local_port}
remote_port = ${remote_port}

EOF
			;;
		http|https)
			while true; do
				read -e -p "请输入绑定域名(如 www.cong86.cn): " custom_domains
				custom_domains=$(echo "$custom_domains" | xargs)
				if [ -z "$custom_domains" ]; then
					echo "添加失败：域名不能为空，请重新输入。"
					continue
				fi
				if ! is_valid_domain "$custom_domains"; then
					echo "添加失败：域名格式不正确，请输入纯域名，不要带 http://、https://、端口或路径。"
					continue
				fi
				duplicate_domain=0
				if [ -f /home/frp/frpc.toml ]; then
					while IFS= read -r existing_domain; do
						[ -z "$existing_domain" ] && continue
						if [ "$existing_domain" = "$custom_domains" ]; then
							duplicate_domain=1
							break
						fi
					done < <(awk -F= '/^custom_domains = / {gsub(/[" ]/, "", $2); gsub(/,/, "\n", $2); print $2}' /home/frp/frpc.toml)
				fi
				if [ "$duplicate_domain" -eq 1 ]; then
					echo "添加失败：域名 $custom_domains 已存在，请重新输入其他域名。"
					continue
				fi
				break
			done
			cp -f /home/frp/frpc.toml /home/frp/frpc.toml.bak 2>/dev/null || true
			cat <<EOF >> /home/frp/frpc.toml
[$service_name]
type = ${service_type}
local_ip = ${local_ip}
local_port = ${local_port}
custom_domains = ${custom_domains}

EOF
			;;
	esac

	echo "服务 $service_name 已成功添加到 frpc.toml"
	if docker restart frpc >/dev/null 2>&1; then
		echo "frpc 已重启。"
	else
		echo "警告：frpc 重启失败，请检查 /home/frp/frpc.toml 配置。"
		return 1
	fi
}

delete_forwarding_service() {
	send_stats "删除frp内网服务"
	read -e -p "请输入需要删除的服务名称: " service_name
	service_name=$(echo "$service_name" | xargs)
	if [ -z "$service_name" ]; then
		echo "删除失败：服务名称不能为空。"
		return 1
	fi
	if [ ! -f /home/frp/frpc.toml ] || ! grep -qE "^\[$service_name\]$" /home/frp/frpc.toml; then
		echo "删除失败：服务 $service_name 不存在。"
		return 1
	fi

	echo "即将删除服务：$service_name"
	awk -v svc="$service_name" '
		BEGIN { in_section=0 }
		$0 == "[" svc "]" { in_section=1; print; next }
		/^\[.*\]$/ && in_section { exit }
		in_section { print }
	' /home/frp/frpc.toml

	read -e -p "确认删除服务 $service_name 吗？(y/N): " confirm_delete
	confirm_delete=$(echo "$confirm_delete" | tr '[:upper:]' '[:lower:]' | xargs)
	if [ "$confirm_delete" != "y" ] && [ "$confirm_delete" != "yes" ]; then
		echo "已取消删除。"
		return 0
	fi

	cp -f /home/frp/frpc.toml /home/frp/frpc.toml.bak 2>/dev/null || true
	sed -i "/\[$service_name\]/,/^$/d" /home/frp/frpc.toml
	echo "服务 $service_name 已成功从 frpc.toml 删除"
	if docker restart frpc >/dev/null 2>&1; then
		echo "frpc 已重启。"
	else
		echo "警告：frpc 重启失败，请检查 /home/frp/frpc.toml 配置。"
		return 1
	fi
}

list_forwarding_services() {
	local config_file="$1"

	# 打印表头
	printf "%-20s %-25s %-40s %-10s\n" "服务名称" "内网地址" "外网地址/域名" "协议"

	awk '
	function trim_value(s) {
		gsub(/"|'"'"'/, "", s)
		gsub(/^ +| +$/, "", s)
		return s
	}

	function print_service() {
		if (current_service != "" && current_service != "common" && local_ip != "" && local_port != "") {
			if (type == "http" || type == "https") {
				if (custom_domains != "") {
					printf "%-16s %-21s %-36s %-10s\n", current_service, local_ip ":" local_port, custom_domains, type
				} else {
					printf "%-16s %-21s %-36s %-10s\n", current_service, local_ip ":" local_port, "(未设置域名)", type
				}
			} else {
				printf "%-16s %-21s %-36s %-10s\n", current_service, local_ip ":" local_port, server_addr ":" remote_port, type
			}
		}
	}

	BEGIN {
		server_addr=""
		server_port=""
		current_service=""
		local_ip=""
		local_port=""
		remote_port=""
		custom_domains=""
		type=""
	}

	/^server_addr = / {
		server_addr=trim_value($3)
	}

	/^server_port = / {
		server_port=trim_value($3)
	}

	/^\[.*\]/ {
		print_service()
		if ($1 != "[common]") {
			gsub(/[\[\]]/, "", $1)
			current_service=$1
			local_ip=""
			local_port=""
			remote_port=""
			custom_domains=""
			type=""
		}
	}

	/^local_ip = / {
		local_ip=trim_value($3)
	}

	/^local_port = / {
		local_port=trim_value($3)
	}

	/^remote_port = / {
		remote_port=trim_value($3)
	}

	/^custom_domains = / {
		custom_domains=trim_value($3)
	}

	/^type = / {
		type=trim_value($3)
	}

	END {
		print_service()
	}' "$config_file"
}

sort_forwarding_services_by_remote_port() {
	send_stats "按外网端口排序frpc服务"
	local config_file="/home/frp/frpc.toml"

	if [ ! -f "$config_file" ]; then
		echo "排序失败：未找到 $config_file"
		return 1
	fi

	cp -f "$config_file" "${config_file}.bak" 2>/dev/null || true

	local tmp_dir
	tmp_dir=$(mktemp -d)
	if [ -z "$tmp_dir" ] || [ ! -d "$tmp_dir" ]; then
		echo "排序失败：无法创建临时目录。"
		return 1
	fi

	awk -v out_dir="$tmp_dir" '
	function flush_section(    order,key,file,m) {
		if (section_name == "") return

		file = sprintf("%s/sec_%06d.toml", out_dir, section_index)
		printf "%s", section_body > file
		close(file)

		if (section_name == "common") {
			order = 0
			key = 0
		} else {
			order = 1
			key = 999999
			if (match(section_body, /(^|\n)remote_port = *([0-9]+)/, m)) {
				key = m[2] + 0
			}
		}

		printf "%d\t%09d\t%06d\t%s\n", order, key, section_index, file
	}

	BEGIN {
		section_name = ""
		section_body = ""
		section_index = 0
	}

	/^\[.*\]$/ {
		flush_section()
		section_index++
		section_name = $0
		gsub(/[\[\]]/, "", section_name)
		section_body = $0 "\n"
		next
	}

	{
		if (section_name != "") {
			section_body = section_body $0 "\n"
		}
	}

	END {
		flush_section()
	}
	' "$config_file" > "$tmp_dir/index.tsv"

	if [ ! -s "$tmp_dir/index.tsv" ]; then
		echo "排序失败：未解析到有效服务段。"
		rm -rf "$tmp_dir"
		return 1
	fi

	sort -t $'\t' -k1,1n -k2,2n -k3,3n "$tmp_dir/index.tsv" | awk -F'\t' '{print $4}' | while IFS= read -r part_file; do
		cat "$part_file"
		echo
	done > "$tmp_dir/frpc.sorted.toml"

	if [ ! -s "$tmp_dir/frpc.sorted.toml" ]; then
		echo "排序失败：排序后配置为空，已取消覆盖。"
		rm -rf "$tmp_dir"
		return 1
	fi

	mv "$tmp_dir/frpc.sorted.toml" "$config_file"
	rm -rf "$tmp_dir"

	echo "已按外网端口升序完成排序（无 remote_port 的服务放在最后）。"
	if docker restart frpc >/dev/null 2>&1; then
		echo "frpc 已重启。"
	else
		echo "警告：frpc 重启失败，请检查 /home/frp/frpc.toml 配置。"
		return 1
	fi
}

frpc_panel() {
	send_stats "FRP客户端"
	local app_id="56"
	local docker_name="frpc"
	local docker_port=8055
	while true; do
		clear
		check_frp_app
		check_docker_image_update $docker_name
		echo -e "FRP客户端 $check_frp $update_status"
		echo "与服务端对接，对接后可创建内网穿透服务到互联网访问"
		echo "官网介绍: ${gh_https_url}github.com/fatedier/frp/"
		echo "视频教学: https://www.bilibili.com/video/BV1yMw6e2EwL?t=173.9"
		echo "------------------------"
		if [ -d "/home/frp/" ]; then
			[ -f /home/frp/frpc.toml ] || cp /home/frp/frp_0.61.0_linux_amd64/frpc.toml /home/frp/frpc.toml
			list_forwarding_services "/home/frp/frpc.toml"
		fi
		echo ""
		echo "------------------------"
		echo "1. 安装               2. 更新               3. 卸载"
		echo "------------------------"
		echo "4. 添加对外服务       5. 删除对外服务       6. 手动配置服务"
		echo "------------------------"
		echo "7. 按外网端口升序排序"
		echo "------------------------"
		echo "0. 返回上一级选单"
		echo "------------------------"
		read -e -p "输入你的选择: " choice
		case $choice in
			1)
				install jq grep ss
				install_docker
				configure_frpc

				add_app_id || return 1
				echo "FRP客户端已经安装完成"
				;;
			2)
				crontab -l | grep -v 'frpc' | crontab - > /dev/null 2>&1
				tmux kill-session -t frpc >/dev/null 2>&1
				docker rm -f frpc && docker rmi kjlion/frp:alpine >/dev/null 2>&1
				[ -f /home/frp/frpc.toml ] || cp /home/frp/frp_0.61.0_linux_amd64/frpc.toml /home/frp/frpc.toml
				donlond_frp frpc

				add_app_id || return 1
				echo "FRP客户端已经更新完成"
				;;

			3)
				crontab -l | grep -v 'frpc' | crontab - > /dev/null 2>&1
				tmux kill-session -t frpc >/dev/null 2>&1
				docker rm -f frpc && docker rmi kjlion/frp:alpine
				rm -rf /home/frp
				close_port 8055

				remove_app_id || return 1
				echo "应用已卸载"
				;;

			4)
				add_forwarding_service
				;;

			5)
				delete_forwarding_service
				;;

			6)
				install nano
				nano /home/frp/frpc.toml
				docker restart frpc
				;;

			7)
				sort_forwarding_services_by_remote_port
				;;

			*)
				break
				;;
		esac
		break_end
	done
}

frps_panel() {
	send_stats "FRP服务端"
	local app_id="55"
	local docker_name="frps"
	local docker_port=8056
	while true; do
		clear
		check_frp_app
		check_docker_image_update $docker_name
		echo -e "FRP服务端 $check_frp $update_status"
		echo "构建FRP内网穿透服务环境，将无公网IP的设备暴露到互联网"
		echo "官网介绍: ${gh_https_url}github.com/fatedier/frp/"
		echo "视频教学: https://www.bilibili.com/video/BV1yMw6e2EwL?t=124.0"
		if [ -d "/home/frp/" ]; then
			check_docker_app_ip
			frps_main_ports
		fi
		echo ""
		echo "------------------------"
		echo "1. 安装                  2. 更新                  3. 卸载"
		echo "------------------------"
		echo "5. 内网服务域名访问      6. 删除域名访问"
		echo "------------------------"
		echo "7. 允许IP+端口访问       8. 阻止IP+端口访问"
		echo "------------------------"
		echo "00. 刷新服务状态         0. 返回上一级选单"
		echo "------------------------"
		read -e -p "输入你的选择: " choice
		case $choice in
			1)
				install jq grep ss
				install_docker
				generate_frps_config

				add_app_id || return 1
				echo "FRP服务端已经安装完成"
				;;
			2)
				crontab -l | grep -v 'frps' | crontab - > /dev/null 2>&1
				tmux kill-session -t frps >/dev/null 2>&1
				docker rm -f frps && docker rmi kjlion/frp:alpine >/dev/null 2>&1
				[ -f /home/frp/frps.toml ] || cp /home/frp/frp_0.61.0_linux_amd64/frps.toml /home/frp/frps.toml
				donlond_frp frps

				add_app_id || return 1
				echo "FRP服务端已经更新完成"
				;;
			3)
				crontab -l | grep -v 'frps' | crontab - > /dev/null 2>&1
				tmux kill-session -t frps >/dev/null 2>&1
				docker rm -f frps && docker rmi kjlion/frp:alpine
				rm -rf /home/frp

				close_port 8055 8056

				remove_app_id || return 1
				echo "应用已卸载"
				;;
			5)
				echo "将内网穿透服务反代成域名访问"
				send_stats "FRP对外域名访问"
				add_yuming
				read -e -p "请输入你的内网穿透服务端口: " frps_port
				ldnmp_Proxy ${yuming} 127.0.0.1 ${frps_port}
				block_host_port "$frps_port" "$ipv4_address" || return 1
				;;
			6)
				echo "域名格式 example.com 不带https://"
				web_del
				;;

			7)
				send_stats "允许IP访问"
				read -e -p "请输入需要放行的端口: " frps_port
				clear_host_port_rules "$frps_port" "$ipv4_address" || return 1
				;;

			8)
				send_stats "阻止IP访问"
				echo "如果你已经反代域名访问了，可用此功能阻止IP+端口访问，这样更安全。"
				read -e -p "请输入需要阻止的端口: " frps_port
				block_host_port "$frps_port" "$ipv4_address" || return 1
				;;

			00)
				send_stats "刷新FRP服务状态"
				echo "已经刷新FRP服务状态"
				;;

			*)
				break
				;;
		esac
		break_end
	done
}

net_menu() {

	send_stats "网卡管理工具"
	show_nics() {
		echo "================ 当前网卡信息 ================"
		printf "%-18s %-12s %-20s %-26s\n" "网卡名" "状态" "IP地址" "MAC地址"
		echo "------------------------------------------------"
		for nic in $(ls /sys/class/net); do
			state=$(cat /sys/class/net/$nic/operstate 2>/dev/null)
			ipaddr=$(ip -4 addr show $nic | awk '/inet /{print $2}' | head -n1)
			mac=$(cat /sys/class/net/$nic/address 2>/dev/null)
			printf "%-15s %-10s %-18s %-20s\n" "$nic" "$state" "${ipaddr:-无}" "$mac"
		done
		echo "================================================"
	}

	while true; do
		clear
		show_nics
		echo
		echo "=========== 网卡管理菜单 ==========="
		echo "1. 启用网卡"
		echo "2. 禁用网卡"
		echo "3. 查看网卡详细信息"
		echo "4. 刷新网卡信息"
		echo "0. 返回上一级选单"
		echo "===================================="
		read -erp "请选择操作: " choice

		case $choice in
			1)
				send_stats "启用网卡"
				read -erp "请输入要启用的网卡名: " nic
				if ip link show "$nic" &>/dev/null; then
					ip link set "$nic" up && echo "✔ 网卡 $nic 已启用"
				else
					echo "✘ 网卡不存在"
				fi
				read -erp "按回车继续..."
				;;
			2)
				send_stats "禁用网卡"
				read -erp "请输入要禁用的网卡名: " nic
				if ip link show "$nic" &>/dev/null; then
					ip link set "$nic" down && echo "✔ 网卡 $nic 已禁用"
				else
					echo "✘ 网卡不存在"
				fi
				read -erp "按回车继续..."
				;;
			3)
				send_stats "查看网卡详情"
				read -erp "请输入要查看的网卡名: " nic
				if ip link show "$nic" &>/dev/null; then
					echo "========== $nic 详细信息 =========="
					ip addr show "$nic"
					ethtool "$nic" 2>/dev/null | head -n 10
				else
					echo "✘ 网卡不存在"
				fi
				read -erp "按回车继续..."
				;;
			4)
				send_stats "刷新网卡信息"
				continue
				;;
			*)
				break
				;;
		esac
	done
}
