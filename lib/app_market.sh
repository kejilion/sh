#!/bin/bash
# kejilion.sh module: app_market
kj_require core || return 1

kpanel_app_progress() {
	[ "${KJ_APP_NONINTERACTIVE:-}" = "1" ] || return 0
	printf 'KPANEL_PROGRESS %s %s\n' "$1" "$2"
}

kpanel_app_interactive_manage_choice() {
	local target_variable="$1"
	local selected_choice=""

	if [ "${KJ_APP_MARKER_RECOVERY:-0}" != "1" ]; then
		kpanel_app_verified_service true || return 1
	fi
	read -r -e -p "请输入你的选择: " selected_choice || return 1
	if [[ ! "$selected_choice" =~ ^[0-9]+$ ]]; then
		echo "错误: KPanel 应用管理终端只接受菜单编号"
		return 1
	fi
	printf -v "$target_variable" '%s' "$selected_choice"
}

kpanel_app_interactive_choice() {
	local target_variable="$1"

	[ "${KJ_APP_INTERACTIVE:-}" = "1" ] || return 2
	case "${KJ_APP_ACTION:-}" in
		install)
			printf -v "$target_variable" '%s' "1"
			;;
		update)
			kpanel_app_verified_service true || return 1
			printf -v "$target_variable" '%s' "2"
			;;
		uninstall)
			kpanel_app_verified_service true || return 1
			printf -v "$target_variable" '%s' "3"
			;;
		manage)
			kpanel_app_interactive_manage_choice "$target_variable"
			;;
		direct_access)
			kpanel_app_verified_service true || return 1
			case "${KJ_APP_ACCESS_MODE:-}" in
				direct)
					printf -v "$target_variable" '%s' "7"
					;;
				domain_only)
					printf -v "$target_variable" '%s' "8"
					;;
				*)
					echo "错误: KPanel 未提供有效的应用访问模式"
					return 1
					;;
			esac
			;;
		*)
			echo "错误: KPanel 交互终端不支持此应用操作"
			return 1
			;;
	esac
}

kpanel_app_service_name() {
	local service_name="${docker_app_service:-${docker_name:-}}"

	if [[ ! "$service_name" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$ ]]; then
		echo "错误: 应用主容器名称无效" >&2
		return 1
	fi
	printf '%s\n' "$service_name"
}

kpanel_app_verified_service() {
	local verify_expected="${1:-true}"
	local service_name=""
	local container_id=""
	local expected_id="${KJ_APP_EXPECTED_CONTAINER_ID:-}"

	service_name="$(kpanel_app_service_name)" || return 1
	container_id="$(docker inspect --format '{{.Id}}' "$service_name" 2>/dev/null)" || {
		echo "错误: 未发现应用主容器 ${service_name}" >&2
		return 1
	}
	[ -n "$container_id" ] || {
		echo "错误: 无法确认应用主容器 ${service_name}" >&2
		return 1
	}
	if [ "$verify_expected" = "true" ] && [ -n "$expected_id" ] &&
		[ "$container_id" != "$expected_id" ]; then
		echo "错误: 应用主容器已变化，请刷新面板后重试" >&2
		return 1
	fi
	printf '%s\n' "$service_name"
}

kpanel_app_access_path() {
	if [[ ! "${docker_name:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$ ]]; then
		echo "错误: 应用状态文件名称无效" >&2
		return 1
	fi
	printf '/home/docker/%s_access.conf\n' "$docker_name"
}

kpanel_app_read_access_mode() {
	local access_path=""
	local access_mode=""
	local service_name=""
	local container_ips=""
	local container_ip=""
	local all_blocked="true"

	access_path="$(kpanel_app_access_path)" || return 1
	if [ -f "$access_path" ] && [ ! -L "$access_path" ]; then
		access_mode="$(tr -d '\r\n' < "$access_path" 2>/dev/null)"
	fi
	case "$access_mode" in
		direct|domain_only)
			printf '%s\n' "$access_mode"
			return 0
			;;
	esac
	service_name="$(kpanel_app_service_name)" || return 1
	container_ips="$(get_container_ipv4_addresses "$service_name")"
	if [ -n "$container_ips" ] && command -v iptables >/dev/null 2>&1; then
		while IFS= read -r container_ip; do
			if ! iptables -C DOCKER-USER -p tcp -d "$container_ip" -j DROP >/dev/null 2>&1; then
				all_blocked="false"
				break
			fi
		done <<< "$container_ips"
	else
		all_blocked="false"
	fi
	if [ "$all_blocked" = "true" ]; then
		printf '%s\n' "domain_only"
	else
		printf '%s\n' "direct"
	fi
}

kpanel_app_write_access_mode() {
	local access_mode="$1"
	local access_path=""
	local temporary=""

	case "$access_mode" in
		direct|domain_only) ;;
		*)
			echo "错误: 不支持的应用访问模式" >&2
			return 1
			;;
	esac
	setup_docker_dir || return 1
	access_path="$(kpanel_app_access_path)" || return 1
	temporary="$(mktemp "/home/docker/.${docker_name}_access.XXXXXX")" || return 1
	if ! printf '%s\n' "$access_mode" > "$temporary" ||
		! chmod 0644 "$temporary" ||
		! mv -f "$temporary" "$access_path"; then
		rm -f "$temporary"
		return 1
	fi
}

kpanel_app_apply_access_mode() {
	local access_mode="$1"
	local verify_expected="${2:-true}"
	local service_name=""

	service_name="$(kpanel_app_verified_service "$verify_expected")" || return 1
	ip_address
	case "$access_mode" in
		direct)
			clear_container_rules "$service_name" "$ipv4_address" || return 1
			;;
		domain_only)
			block_container_port "$service_name" "$ipv4_address" || return 1
			;;
		*)
			echo "错误: 不支持的应用访问模式" >&2
			return 1
			;;
	esac
	kpanel_app_write_access_mode "$access_mode"
}

kpanel_app_restore_access_mode() {
	local access_mode="$1"

	# Native updaters such as Dokploy verify and preserve their existing entry.
	# Reapplying port rules would recreate that container and invalidate its identity.
	if [ "${docker_app_update_mode:-}" = "preserve_entry" ]; then
		kpanel_app_write_access_mode "$access_mode"
		return $?
	fi

	if [ "$access_mode" = "domain_only" ]; then
		kpanel_app_apply_access_mode domain_only false
	else
		kpanel_app_write_access_mode direct
	fi
}

kpanel_app_remove_compatibility_state() {
	local access_path=""

	access_path="$(kpanel_app_access_path)" || return 1
	rm -f "/home/docker/${docker_name}_port.conf" "$access_path" || return 1
	if [ -f /home/docker/appno.txt ]; then
		remove_app_id || return 1
	fi
}

kpanel_app_install_port() {
	local requested_port="${KJ_APP_PORT:-${docker_port:-}}"

	case "$requested_port" in
		''|*[!0-9]*)
			echo "错误: KPanel 未提供有效的应用端口"
			return 1
			;;
	esac
	if [ "$requested_port" -lt 1 ] || [ "$requested_port" -gt 65535 ]; then
		echo "错误: KPanel 应用端口必须在 1-65535 之间"
		return 1
	fi
	if kpanel_app_port_in_use "$requested_port"; then
		echo "错误: 端口 ${requested_port} 已被占用"
		return 1
	fi
	docker_port="$requested_port"
	return 0
}

kpanel_app_port_in_use() {
	local requested_port="$1"

	ss -H -lntu 2>/dev/null |
		awk -v requested_port="$requested_port" '
			{
				local_address = $5
				sub(/^.*:/, "", local_address)
				if (local_address == requested_port) {
					found = 1
				}
			}
			END { exit(found ? 0 : 1) }
		'
}

kpanel_app_choose_install_port() {
	local app_port=""

	if [ "${KJ_APP_INTERACTIVE:-}" = "1" ] && [ -n "${KJ_APP_PORT:-}" ]; then
		kpanel_app_install_port
		return $?
	fi
	while true; do
		read -e -p "输入应用对外服务端口，回车默认使用${docker_port}端口: " app_port
		app_port=${app_port:-${docker_port}}

		if kpanel_app_port_in_use "$app_port"; then
			echo -e "${gl_hong}错误: ${gl_bai}端口 $app_port 已被占用，请更换一个端口"
			send_stats "应用端口已被占用"
		else
			docker_port="$app_port"
			return 0
		fi
	done
}

kpanel_run_docker_app_install() {
	local adapter="$1"

	[ "${KJ_APP_NONINTERACTIVE:-}" = "1" ] || return 2
	if [ "${KJ_APP_ACTION:-}" != "install" ]; then
		echo "错误: KPanel 当前仅允许非交互安装"
		return 1
	fi

	kpanel_app_progress 5 "正在校验端口与宿主机环境"
	kpanel_app_install_port || return 1
	setup_docker_dir || return 1
	check_disk_space "${app_size:-1}" /home/docker || return 1
	kpanel_app_progress 15 "正在准备 Docker 运行环境"
	install jq || return 1
	install_docker || return 1
	kpanel_app_progress 30 "正在执行 kejilion.sh 应用安装函数"

	if [ "$adapter" = "plus" ]; then
		if ! docker_app_install; then
			echo "安装失败: 未登记应用状态"
			return 1
		fi
	else
		if ! docker_rum; then
			echo "安装失败: 未登记应用状态"
			return 1
		fi
	fi

	kpanel_app_progress 90 "正在写入 kejilion.sh 兼容状态"
	echo "$docker_port" > "/home/docker/${docker_name}_port.conf"
	add_app_id || return 1
	if [ "${KJ_APP_ACCESS_MODE:-direct}" = "domain_only" ]; then
		kpanel_app_apply_access_mode domain_only false || return 1
	else
		kpanel_app_write_access_mode direct || return 1
	fi
	if [ "$adapter" = "standard" ]; then
		[ -n "${docker_use:-}" ] && $docker_use
		[ -n "${docker_passwd:-}" ] && $docker_passwd
	fi
	kpanel_app_progress 100 "应用安装完成"
	echo "$docker_name 已经安装完成"
	return 0
}

kpanel_run_docker_app_action() {
	local adapter="$1"
	local action="${KJ_APP_ACTION:-}"
	local service_name=""
	local access_mode=""

	[ "${KJ_APP_NONINTERACTIVE:-}" = "1" ] || return 2
	case "$action" in
		install)
			kpanel_run_docker_app_install "$adapter"
			return $?
			;;
		update|uninstall|direct_access) ;;
		*)
			echo "错误: KPanel 不支持此应用操作"
			return 1
			;;
	esac

	kpanel_app_progress 5 "正在核对 kejilion.sh 安装标记与主容器"
	service_name="$(kpanel_app_verified_service true)" || return 1
	if ! grep -qxF "${app_id}" /home/docker/appno.txt 2>/dev/null; then
		if [ "${KJ_APP_RECONCILE_MARKER:-0}" != "1" ]; then
			echo "错误: 未发现 kejilion.sh 应用安装标记"
			return 1
		fi
		kpanel_app_progress 10 "正在修复 kejilion.sh 应用安装标记"
		add_app_id || return 1
	fi

	case "$action" in
		update)
			access_mode="$(kpanel_app_read_access_mode)" || return 1
			kpanel_app_verified_service true >/dev/null || return 1
			kpanel_app_progress 25 "正在执行 kejilion.sh 原生更新函数"
			if [ "$adapter" = "plus" ]; then
				docker_app_update || return 1
			else
				docker rm -f "$docker_name" || return 1
				docker rmi -f "$docker_img" >/dev/null 2>&1 || true
				docker_rum || return 1
			fi
			kpanel_app_verified_service false >/dev/null || return 1
			add_app_id || return 1
			kpanel_app_progress 80 "正在恢复应用访问策略"
			kpanel_app_restore_access_mode "$access_mode" || return 1
			if [ "$adapter" = "standard" ]; then
				[ -n "${docker_use:-}" ] && $docker_use
				[ -n "${docker_passwd:-}" ] && $docker_passwd
			fi
			kpanel_app_progress 100 "应用更新完成"
			echo "$service_name 已经更新完成"
			;;
		uninstall)
			kpanel_app_verified_service true >/dev/null || return 1
			kpanel_app_progress 25 "正在执行 kejilion.sh 原生卸载函数"
			if [ "$adapter" = "plus" ]; then
				docker_app_uninstall || return 1
			else
				docker rm -f "$docker_name" || return 1
				docker rmi -f "$docker_img" >/dev/null 2>&1 || true
				rm -rf "/home/docker/$docker_name" || return 1
			fi
			if docker inspect "$service_name" >/dev/null 2>&1; then
				echo "错误: 卸载函数完成后主容器仍然存在"
				return 1
			fi
			kpanel_app_remove_compatibility_state || return 1
			kpanel_app_progress 100 "应用卸载完成"
			echo "$service_name 已经卸载完成"
			;;
		direct_access)
			access_mode="${KJ_APP_ACCESS_MODE:-}"
			case "$access_mode" in
				direct|domain_only) ;;
				*)
					echo "错误: KPanel 未提供有效的应用访问模式"
					return 1
					;;
			esac
			kpanel_app_progress 40 "正在执行 kejilion.sh IP+端口访问策略"
			kpanel_app_apply_access_mode "$access_mode" true || return 1
			kpanel_app_progress 100 "应用访问策略更新完成"
			;;
	esac
	return 0
}

docker_app() {
send_stats "${docker_name}管理"

if [ "${KJ_APP_NONINTERACTIVE:-}" = "1" ]; then
	kpanel_run_docker_app_action standard
	return $?
fi

while true; do
	clear
	check_docker_app
	check_docker_image_update "${docker_app_service:-$docker_name}"
	echo -e "$docker_name $check_docker $update_status"
	echo "$docker_describe"
	echo "$docker_url"
	if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "$docker_name"; then
		if [ ! -f "/home/docker/${docker_name}_port.conf" ]; then
			local docker_port=$(docker port "$docker_name" | head -n1 | awk -F'[:]' '/->/ {print $NF; exit}')
			docker_port=${docker_port:-0000}
			echo "$docker_port" > "/home/docker/${docker_name}_port.conf"
		fi
		local docker_port=$(cat "/home/docker/${docker_name}_port.conf")
		check_docker_app_ip
	fi
	echo ""
	echo "------------------------"
	echo "1. 安装              2. 更新            3. 卸载"
	echo "------------------------"
	echo "5. 添加域名访问      6. 删除域名访问"
	echo "7. 允许IP+端口访问   8. 阻止IP+端口访问"
	echo "------------------------"
	echo "0. 返回上一级选单"
	echo "------------------------"
	if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
		kpanel_app_interactive_choice choice || return 1
	else
		read -e -p "请输入你的选择: " choice
	fi
	local action_status=0
	 case $choice in
		1)
			setup_docker_dir
			check_disk_space $app_size /home/docker
			kpanel_app_choose_install_port || return 1

			install jq
			install_docker
			if ! docker_rum; then
				echo -e "${gl_hong}安装失败: ${gl_bai}应用容器未能启动。"
				if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
					return 1
				fi
			fi
			echo "$docker_port" > "/home/docker/${docker_name}_port.conf"

			add_app_id || return 1
			kpanel_app_write_access_mode direct

			clear
			echo "$docker_name 已经安装完成"
			check_docker_app_ip
			echo ""
			$docker_use
			$docker_passwd
			send_stats "安装$docker_name"
			;;
		2)
			docker rm -f "$docker_name"
			docker rmi -f "$docker_img"
			if ! docker_rum; then
				echo -e "${gl_hong}更新失败: ${gl_bai}应用容器未能重新启动。"
				if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
					return 1
				fi
			fi

			add_app_id || return 1
			kpanel_app_restore_access_mode "$(kpanel_app_read_access_mode)"

			clear
			echo "$docker_name 已经安装完成"
			check_docker_app_ip
			echo ""
			$docker_use
			$docker_passwd
			send_stats "更新$docker_name"
			;;
		3)
			if ! docker rm -f "$docker_name"; then
				echo -e "${gl_hong}卸载失败: ${gl_bai}应用容器未能删除。"
				if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
					return 1
				fi
			fi
			docker rmi -f "$docker_img"
			rm -rf "/home/docker/$docker_name"
			rm -f /home/docker/${docker_name}_port.conf
			rm -f /home/docker/${docker_name}_access.conf

			remove_app_id || return 1
			echo "应用已卸载"
			send_stats "卸载$docker_name"
			;;

		5)
			echo "${docker_name}域名访问设置"
			send_stats "${docker_name}域名访问设置"
			add_yuming
			ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
			block_container_port "$docker_name" "$ipv4_address" || return 1
			kpanel_app_write_access_mode domain_only || action_status=1
			;;

		6)
			echo "域名格式 example.com 不带https://"
			web_del || action_status=1
			;;

		7)
			send_stats "允许IP访问 ${docker_name}"
			clear_container_rules "$docker_name" "$ipv4_address" || return 1
			kpanel_app_write_access_mode direct || action_status=1
			;;

		8)
			send_stats "阻止IP访问 ${docker_name}"
			block_container_port "$docker_name" "$ipv4_address" || return 1
			kpanel_app_write_access_mode domain_only || action_status=1
			;;

		*)
			break
			;;
	 esac
	 if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
		return "$action_status"
	 fi
	 break_end
done

}

docker_app_plus() {
	send_stats "$app_name"
	if [ "${KJ_APP_NONINTERACTIVE:-}" = "1" ]; then
		kpanel_run_docker_app_action plus
		return $?
	fi
	while true; do
		clear
		check_docker_app
		check_docker_image_update $docker_name
		echo -e "$app_name $check_docker $update_status"
		echo "$app_text"
		echo "$app_url"
		local docker_check_name="${docker_app_service:-$docker_name}"
		if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "$docker_check_name"; then
			if [ ! -f "/home/docker/${docker_name}_port.conf" ]; then
				local docker_port=$(docker port "$docker_check_name" | head -n1 | awk -F'[:]' '/->/ {print $NF; exit}')
				docker_port=${docker_port:-0000}
				echo "$docker_port" > "/home/docker/${docker_name}_port.conf"
			fi
			local docker_port=$(cat "/home/docker/${docker_name}_port.conf")
			check_docker_app_ip
		fi
		echo ""
		echo "------------------------"
		echo "1. 安装             2. 更新             3. 卸载"
		echo "------------------------"
		echo "5. 添加域名访问     6. 删除域名访问"
		echo "7. 允许IP+端口访问  8. 阻止IP+端口访问"
		echo "------------------------"
		echo "0. 返回上一级选单"
		echo "------------------------"
		if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
			kpanel_app_interactive_choice choice || return 1
		else
			read -e -p "输入你的选择: " choice
		fi
		local action_status=0
		case $choice in
			1)
				setup_docker_dir
				check_disk_space $app_size /home/docker

				kpanel_app_choose_install_port || return 1

				install jq
				install_docker
				if docker_app_install; then
					echo "$docker_port" > "/home/docker/${docker_name}_port.conf"
					add_app_id || return 1
					kpanel_app_write_access_mode direct
					send_stats "$app_name 安装"
				else
					echo -e "${gl_hong}安装失败: ${gl_bai}未登记应用状态，请根据上方错误修复后重试。"
					action_status=1
				fi
				;;

			2)
				if docker_app_update; then
					add_app_id || return 1
					kpanel_app_restore_access_mode "$(kpanel_app_read_access_mode)"
					send_stats "$app_name 更新"
				else
					echo -e "${gl_hong}更新失败: ${gl_bai}已保留原应用登记状态。"
					action_status=1
				fi
				;;

			3)
				if docker_app_uninstall; then
					rm -f /home/docker/${docker_name}_port.conf
					rm -f /home/docker/${docker_name}_access.conf
					remove_app_id || return 1
					send_stats "$app_name 卸载"
				else
					echo -e "${gl_hong}卸载失败: ${gl_bai}已保留应用登记状态。"
					action_status=1
				fi
				;;

			5)
				echo "${docker_name}域名访问设置"
				send_stats "${docker_name}域名访问设置"
				add_yuming
				ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
				local docker_check_name="${docker_app_service:-$docker_name}"
				block_container_port "$docker_check_name" "$ipv4_address" || return 1
				kpanel_app_write_access_mode domain_only || action_status=1

				;;
			6)
				echo "域名格式 example.com 不带https://"
				web_del || action_status=1
				;;
			7)
				send_stats "允许IP访问 ${docker_name}"
				local docker_check_name="${docker_app_service:-$docker_name}"
				clear_container_rules "$docker_check_name" "$ipv4_address" || return 1
				kpanel_app_write_access_mode direct || action_status=1
				;;
			8)
				send_stats "阻止IP访问 ${docker_name}"
				local docker_check_name="${docker_app_service:-$docker_name}"
				block_container_port "$docker_check_name" "$ipv4_address" || return 1
				kpanel_app_write_access_mode domain_only || action_status=1
				;;
			*)
				break
				;;
		esac
		if [ "${KJ_APP_INTERACTIVE:-}" = "1" ]; then
			return "$action_status"
		fi
		break_end
	done
}

prometheus_install() {

local PROMETHEUS_DIR="/home/docker/monitoring/prometheus"
local GRAFANA_DIR="/home/docker/monitoring/grafana"
local NETWORK_NAME="monitoring"

# Create necessary directories
mkdir -p $PROMETHEUS_DIR
mkdir -p $GRAFANA_DIR

# Set correct ownership for Grafana directory
chown -R 472:472 $GRAFANA_DIR

if [ ! -f "$PROMETHEUS_DIR/prometheus.yml" ]; then
	curl -o "$PROMETHEUS_DIR/prometheus.yml" ${gh_proxy}raw.githubusercontent.com/kejilion/config/refs/heads/main/prometheus/prometheus.yml
fi

# Create Docker network for monitoring
docker network create $NETWORK_NAME

# Run Node Exporter container
docker run -d \
  --name=node-exporter \
  --network $NETWORK_NAME \
  --restart=always \
  prom/node-exporter

# Run Prometheus container
docker run -d \
  --name prometheus \
  -v $PROMETHEUS_DIR/prometheus.yml:/etc/prometheus/prometheus.yml \
  -v $PROMETHEUS_DIR/data:/prometheus \
  --network $NETWORK_NAME \
  --restart=always \
  --user 0:0 \
  prom/prometheus:latest

# Run Grafana container
docker run -d \
  --name grafana \
  -p ${docker_port}:3000 \
  -v $GRAFANA_DIR:/var/lib/grafana \
  --network $NETWORK_NAME \
  --restart=always \
  grafana/grafana:latest

}

check_panel_app() {
if $lujing > /dev/null 2>&1; then
	check_panel="${gl_lv}已安装${gl_bai}"
else
	check_panel=""
fi
}

install_panel() {
send_stats "${panelname}管理"
while true; do
	clear
	check_panel_app
	echo -e "$panelname $check_panel"
	echo "${panelname}是一款时下流行且强大的运维管理面板。"
	echo "官网介绍: $panelurl "

	echo ""
	echo "------------------------"
	echo "1. 安装            2. 管理            3. 卸载"
	echo "------------------------"
	echo "0. 返回上一级选单"
	echo "------------------------"
	read -e -p "请输入你的选择: " choice
	 case $choice in
		1)
			check_disk_space 1
			install wget
			iptables_open
			panel_app_install

			add_app_id || return 1
			send_stats "${panelname}安装"
			;;
		2)
			panel_app_manage

			add_app_id || return 1
			send_stats "${panelname}控制"

			;;
		3)
			panel_app_uninstall

			remove_app_id || return 1
			send_stats "${panelname}卸载"
			;;
		*)
			break
			;;
	 esac
	 break_end
done

}

generate_access_urls() {
	# 首先获取所有端口
	get_frp_ports

	# 检查是否有非 8055/8056 的端口
	local has_valid_ports=false
	for port in "${ports[@]}"; do
		if [[ $port != "8055" && $port != "8056" ]]; then
			has_valid_ports=true
			break
		fi
	done

	# 只在有有效端口时显示标题和内容
	if [ "$has_valid_ports" = true ]; then
		echo "FRP服务对外访问地址:"

		# 处理 IPv4 地址
		for port in "${ports[@]}"; do
			if [[ $port != "8055" && $port != "8056" ]]; then
				echo "http://${ipv4_address}:${port}"
			fi
		done

		# 处理 IPv6 地址（如果存在）
		if [ -n "$ipv6_address" ]; then
			for port in "${ports[@]}"; do
				if [[ $port != "8055" && $port != "8056" ]]; then
					echo "http://[${ipv6_address}]:${port}"
				fi
			done
		fi

		# 处理 HTTPS 配置
		for port in "${ports[@]}"; do
			if [[ $port != "8055" && $port != "8056" ]]; then
				local frps_search_pattern="${ipv4_address}:${port}"
				local frps_search_pattern2="127.0.0.1:${port}"
				for file in /home/web/conf.d/*.conf; do
					if [ -f "$file" ]; then
						if grep -q "$frps_search_pattern" "$file" 2>/dev/null || grep -q "$frps_search_pattern2" "$file" 2>/dev/null; then
							echo "https://$(basename "$file" .conf)"
						fi
					fi
				done
			fi
		done
	fi
}

kpanel_app_source_config() {
	local custom_app="$1" snapshot result
	snapshot=$(mktemp "${TMPDIR:-/tmp}/kpanel-app.XXXXXX") || return 1
	if ! kpanel_app_with_lock catalog cp -- "$custom_app" "$snapshot"; then
		rm -f -- "$snapshot"
		return 1
	fi
	# Keep the menu on its PTY; only snapshot creation holds the catalog lock.
	if . "$snapshot"; then result=0; else result=$?; fi
	rm -f -- "$snapshot"
	return "$result"
}

refresh_apps_catalog() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held catalog; then
		kpanel_app_with_lock catalog refresh_apps_catalog "$@"; return $?
	fi
	local apps_dir="$HOME/apps"
	local apps_remote="${gh_proxy}github.com/kejilion/apps.git"

	if [[ -L $apps_dir || -L $apps_dir/.git ]]; then
		echo "应用目录或 .git 是符号链接，已停止刷新。" >&2
		return 1
	fi
	install git || return 1
	if [ -e "$apps_dir" ] && [ ! -d "$apps_dir/.git" ]; then
		echo -e "${gl_hong}错误: ${gl_bai}${apps_dir} 已存在但不是应用市场 Git 仓库，拒绝覆盖。"
		return 1
	fi
	if [ ! -d "$apps_dir/.git" ]; then
		timeout 30s git clone --depth=1 "$apps_remote" "$apps_dir" || {
			echo -e "${gl_hong}应用列表下载失败，拒绝使用不完整配置。${gl_bai}"
			return 1
		}
		return 0
	fi
	if ! timeout 30s git -C "$apps_dir" pull --ff-only "$apps_remote" main; then
		echo -e "${gl_hong}应用列表更新失败，拒绝继续使用可能过期的配置。${gl_bai}"
		echo "请检查网络或 ${apps_dir} 中的本地修改后重试。"
		return 1
	fi
}

run_ai_cli_manager() (
	local app="$1" manager
	case "$app" in claude-code|codex|opencode|antigravity-cli|cursor) ;; *) return 1 ;; esac
	manager=$(mktemp "${TMPDIR:-/tmp}/kejilion-ai-cli.XXXXXX") || return 1
	trap 'rm -f -- "$manager"' EXIT
	curl -fLsS --connect-timeout 15 --max-time 120 "${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/ai_cli_manager.sh" -o "$manager" || return 1
	[ -s "$manager" ] && bash -n "$manager" || return 1
	. "$manager" || return 1
	ai_cli_main "$app"
)

builtin_docker_setup() {
	app_id="$1"
	app_size=1
	docker_use=""
	docker_passwd=""
	shift
	[ "$#" -gt 0 ] || return 0

	builtin_docker_args=("$@")
	docker_rum() {
		# 安装或更新时端口可能已被用户或 KPanel 覆盖。
		docker run -d "${builtin_docker_args[@]/#HOST_PORT:/${docker_port}:}" "$docker_img"
	}
}

kj_app_menu_prompt() {
	  from_menu=1
	  clear
	  echo -e "应用市场"
	  echo -e "${gl_kjlan}-------------------------"

	  local app_numbers="" i
	  if [[ -f /home/docker/appno.txt ]]; then
		  app_numbers=$(</home/docker/appno.txt) || app_numbers=""
	  fi
	  # 按整行匹配应用 ID，名称中的点号也按字面处理。
	  app_numbers=$'\n'$app_numbers$'\n'
	  for i in {1..150}; do
		  if [[ $app_numbers == *$'\n'"$i"$'\n'* ]]; then
			  declare "color$i=${gl_lv}"
		  else
			  declare "color$i=${gl_bai}"
		  fi
	  done

	  echo -e "${gl_kjlan}1.   ${color1}宝塔面板官方版                      ${gl_kjlan}2.   ${color2}aaPanel宝塔国际版"
	  echo -e "${gl_kjlan}3.   ${color3}1Panel新一代管理面板                ${gl_kjlan}4.   ${color4}NginxProxyManager可视化面板"
	  echo -e "${gl_kjlan}5.   ${color5}OpenList多存储文件列表程序          ${gl_kjlan}6.   ${color6}Ubuntu远程桌面网页版"
	  echo -e "${gl_kjlan}7.   ${color7}哪吒探针VPS监控面板                 ${gl_kjlan}8.   ${color8}QB离线BT磁力下载面板"
	  echo -e "${gl_kjlan}9.   ${color9}Poste.io邮件服务器程序              ${gl_kjlan}10.  ${color10}RocketChat多人在线聊天系统"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}11.  ${color11}禅道项目管理软件                    ${gl_kjlan}12.  ${color12}青龙面板定时任务管理平台"
	  echo -e "${gl_kjlan}13.  ${color13}Cloudreve网盘 ${gl_huang}★${gl_bai}                     ${gl_kjlan}14.  ${color14}简单图床图片管理程序"
	  echo -e "${gl_kjlan}15.  ${color15}emby多媒体管理系统                  ${gl_kjlan}16.  ${color16}Speedtest测速面板"
	  echo -e "${gl_kjlan}17.  ${color17}AdGuardHome去广告软件               ${gl_kjlan}18.  ${color18}onlyoffice在线办公OFFICE"
	  echo -e "${gl_kjlan}19.  ${color19}雷池WAF防火墙面板                   ${gl_kjlan}20.  ${color20}portainer容器管理面板"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}21.  ${color21}VScode网页版                        ${gl_kjlan}22.  ${color22}UptimeKuma监控工具"
	  echo -e "${gl_kjlan}23.  ${color23}Memos网页备忘录                     ${gl_kjlan}24.  ${color24}Webtop远程桌面网页版 ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}25.  ${color25}Nextcloud网盘                       ${gl_kjlan}26.  ${color26}QD-Today定时任务管理框架"
	  echo -e "${gl_kjlan}27.  ${color27}Dockge容器堆栈管理面板              ${gl_kjlan}28.  ${color28}LibreSpeed测速工具"
	  echo -e "${gl_kjlan}29.  ${color29}searxng聚合搜索站 ${gl_huang}★${gl_bai}                 ${gl_kjlan}30.  ${color30}PhotoPrism私有相册系统"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}31.  ${color31}StirlingPDF工具大全                 ${gl_kjlan}32.  ${color32}drawio免费的在线图表软件 ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}33.  ${color33}Sun-Panel导航面板                   ${gl_kjlan}34.  ${color34}Pingvin-Share文件分享平台"
	  echo -e "${gl_kjlan}35.  ${color35}极简朋友圈                          ${gl_kjlan}36.  ${color36}LobeChatAI聊天聚合网站"
	  echo -e "${gl_kjlan}37.  ${color37}MyIP工具箱 ${gl_huang}★${gl_bai}                        ${gl_kjlan}38.  ${color38}小雅alist全家桶"
	  echo -e "${gl_kjlan}39.  ${color39}Bililive直播录制工具                ${gl_kjlan}40.  ${color40}webssh网页版SSH连接工具"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}41.  ${color41}耗子管理面板                	 ${gl_kjlan}42.  ${color42}Nexterm远程连接工具"
	  echo -e "${gl_kjlan}43.  ${color43}RustDesk远程桌面(服务端) ${gl_huang}★${gl_bai}          ${gl_kjlan}44.  ${color44}RustDesk远程桌面(中继端) ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}45.  ${color45}Docker加速站            		 ${gl_kjlan}46.  ${color46}GitHub加速站 ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}47.  ${color47}普罗米修斯监控			 ${gl_kjlan}48.  ${color48}普罗米修斯(主机监控)"
	  echo -e "${gl_kjlan}49.  ${color49}普罗米修斯(容器监控)		 ${gl_kjlan}50.  ${color50}补货监控工具"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}51.  ${color51}PVE开小鸡面板			 ${gl_kjlan}52.  ${color52}DPanel容器管理面板"
	  echo -e "${gl_kjlan}53.  ${color53}llama3聊天AI大模型                  ${gl_kjlan}54.  ${color54}AMH主机建站管理面板"
	  echo -e "${gl_kjlan}55.  ${color55}FRP内网穿透(服务端) ${gl_huang}★${gl_bai}	         ${gl_kjlan}56.  ${color56}FRP内网穿透(客户端) ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}57.  ${color57}Deepseek聊天AI大模型                ${gl_kjlan}58.  ${color58}Dify大模型知识库 ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}59.  ${color59}NewAPI大模型资产管理                ${gl_kjlan}60.  ${color60}JumpServer开源堡垒机"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}61.  ${color61}在线翻译服务器			 ${gl_kjlan}62.  ${color62}RAGFlow大模型知识库"
	  echo -e "${gl_kjlan}63.  ${color63}OpenWebUI自托管AI平台 ${gl_huang}★${gl_bai}             ${gl_kjlan}64.  ${color64}it-tools工具箱"
	  echo -e "${gl_kjlan}65.  ${color65}n8n自动化工作流平台 ${gl_huang}★${gl_bai}               ${gl_kjlan}66.  ${color66}yt-dlp视频下载工具"
	  echo -e "${gl_kjlan}67.  ${color67}ddns-go动态DNS管理工具 ${gl_huang}★${gl_bai}            ${gl_kjlan}68.  ${color68}AllinSSL证书管理平台"
	  echo -e "${gl_kjlan}69.  ${color69}SFTPGo文件传输工具                  ${gl_kjlan}70.  ${color70}AstrBot聊天机器人框架"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}71.  ${color71}Navidrome私有音乐服务器             ${gl_kjlan}72.  ${color72}bitwarden密码管理器 ${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}73.  ${color73}LibreTV私有影视                     ${gl_kjlan}74.  ${color74}MoonTV私有影视"
	  echo -e "${gl_kjlan}75.  ${color75}Melody音乐精灵                      ${gl_kjlan}76.  ${color76}在线DOS老游戏"
	  echo -e "${gl_kjlan}77.  ${color77}迅雷离线下载工具                    ${gl_kjlan}78.  ${color78}PandaWiki智能文档管理系统"
	  echo -e "${gl_kjlan}79.  ${color79}Beszel服务器监控                    ${gl_kjlan}80.  ${color80}linkwarden书签管理"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}81.  ${color81}JitsiMeet视频会议                   ${gl_kjlan}82.  ${color82}gpt-load高性能AI透明代理"
	  echo -e "${gl_kjlan}83.  ${color83}komari服务器监控工具                ${gl_kjlan}84.  ${color84}Wallos个人财务管理工具"
	  echo -e "${gl_kjlan}85.  ${color85}immich图片视频管理器                ${gl_kjlan}86.  ${color86}jellyfin媒体管理系统"
	  echo -e "${gl_kjlan}87.  ${color87}SyncTV一起看片神器                  ${gl_kjlan}88.  ${color88}Owncast自托管直播平台"
	  echo -e "${gl_kjlan}89.  ${color89}FileCodeBox文件快递                 ${gl_kjlan}90.  ${color90}matrix去中心化聊天协议"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}91.  ${color91}gitea私有代码仓库                   ${gl_kjlan}92.  ${color92}FileBrowser文件管理器"
	  echo -e "${gl_kjlan}93.  ${color93}Dufs极简静态文件服务器              ${gl_kjlan}94.  ${color94}Gopeed高速下载工具"
	  echo -e "${gl_kjlan}95.  ${color95}paperless文档管理平台               ${gl_kjlan}96.  ${color96}2FAuth自托管二步验证器"
	  echo -e "${gl_kjlan}97.  ${color97}WireGuard组网(服务端)               ${gl_kjlan}98.  ${color98}WireGuard组网(客户端)"
	  echo -e "${gl_kjlan}99.  ${color99}DSM群晖虚拟机                       ${gl_kjlan}100. ${color100}Syncthing点对点文件同步工具"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}101. ${color101}AI视频生成工具                      ${gl_kjlan}102. ${color102}VoceChat多人在线聊天系统"
	  echo -e "${gl_kjlan}103. ${color103}Umami网站统计工具                   ${gl_kjlan}104. ${color104}Stream四层代理转发工具"
	  echo -e "${gl_kjlan}105. ${color105}思源笔记                            ${gl_kjlan}106. ${color106}Drawnix开源白板工具"
	  echo -e "${gl_kjlan}107. ${color107}PanSou网盘搜索                      ${gl_kjlan}108. ${color108}LangBot聊天机器人"
	  echo -e "${gl_kjlan}109. ${color109}ZFile在线网盘                       ${gl_kjlan}110. ${color110}Karakeep书签管理"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}111. ${color111}多格式文件转换工具                  ${gl_kjlan}112. ${color112}Lucky大内网穿透工具"
	  echo -e "${gl_kjlan}113. ${color113}Firefox浏览器                       ${gl_kjlan}114. ${color114}OpenClaw机器人管理工具${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}115. ${color115}Hermes机器人管理工具${gl_huang}★${gl_bai}               ${gl_kjlan}116. ${color116}DeepSeek Harness管理工具${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}117. ${color117}99CDN自建CDN管理平台                ${gl_kjlan}118. ${color118}99DNS智能调度服务"
	  echo -e "${gl_kjlan}119. ${color119}Claude Code编程助手${gl_huang}★${gl_bai}                ${gl_kjlan}120. ${color120}Codex编程助手${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}121. ${color121}OpenCode编程助手${gl_huang}★${gl_bai}                   ${gl_kjlan}122. ${color122}Antigravity CLI编程助手${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}123. ${color123}Cursor CLI编程助手${gl_huang}★${gl_bai}"
	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}第三方应用列表"
  	  echo -e "${gl_kjlan}想要让你的应用出现在这里？查看开发者指南: ${gl_huang}https://dev.kejilion.sh/${gl_bai}"

	  local f base_name app_text line local_header_shown=0
	  for f in "$HOME"/apps/*.conf "$HOME"/apps-local/*.conf; do
		  [[ -f $f && ! -L $f && ! -L ${f%/*} ]] || continue
		  base_name=${f##*/}
		  base_name=${base_name%.conf}
		  if [[ ${f%/*} == "$HOME/apps-local" ]]; then
			  local_app_config_trusted "$base_name" || continue
			  if [[ $local_header_shown == 0 ]]; then
				  echo -e "${gl_kjlan}-------------------------"
				  echo -e "${gl_kjlan}本地应用列表 ${gl_bai}(~/apps-local，未经官方审核)"
				  local_header_shown=1
			  fi
			  if [[ -e $HOME/apps/$base_name.conf || -L $HOME/apps/$base_name.conf ]]; then
				  printf '%b%s%b - 与官方应用同名，已忽略\n' "$gl_huang" "$base_name" "$gl_bai"
				  continue
			  fi
		  fi
		  app_text=""
		  while IFS= read -r line || [[ -n $line ]]; do
			  [[ $line == *app_text=* ]] || continue
			  app_text=${line#*app_text=}
			  app_text=${app_text//[\"\']/}
			  break
		  done < "$f"
		  if [[ $app_numbers == *$'\n'"$base_name"$'\n'* ]]; then
			  printf '%b%s%b - %b%s [已安装]%b\n' "$gl_kjlan" "$base_name" "$gl_bai" "$gl_lv" "$app_text" "$gl_bai"
		  else
			  printf '%b%s%b - %s\n' "$gl_kjlan" "$base_name" "$gl_bai" "$app_text"
		  fi
	  done

	  echo -e "${gl_kjlan}-------------------------"
	  echo -e "${gl_kjlan}b.   ${gl_bai}备份全部应用数据                    ${gl_kjlan}r.   ${gl_bai}还原全部应用数据"
	  echo -e "${gl_kjlan}------------------------"
	  echo -e "${gl_kjlan}0.   ${gl_bai}返回主菜单"
	  echo -e "${gl_kjlan}------------------------${gl_bai}"
	  read -e -p "请输入你的选择: " sub_choice || return 1
}

kj_app_dispatch_external() {
	local sub_choice="$1" from_menu="$2"

		# 直接指定应用时入口已经刷新过，只有在菜单等待选择后才需重新拉取。
		[ "$from_menu" = 0 ] || refresh_apps_catalog || return 1
		local custom_app
		if custom_app=$(resolve_app_config "$sub_choice"); then
			if [ "${KJ_APP_CONCURRENCY:-}" = "1" ]; then
				kpanel_app_source_config "$custom_app"
			else
				. "$custom_app"
			fi
		else
			echo -e "${gl_hong}错误: 未找到编号为 ${sub_choice} 的应用配置${gl_bai}"
			if [[ ${KJ_APP_NONINTERACTIVE:-} == 1 || ${KJ_APP_INTERACTIVE:-} == 1 ]]; then return 1; fi
		fi
}

