#!/bin/bash
# kejilion.sh module: apps_builtin
kj_require core docker app_market || return 1

kj_builtin_app_exec() {
	local _kj_app_num="$1"
	local app_id app_size docker_use docker_passwd
	local -a builtin_docker_args
	case "$_kj_app_num" in
	1)
		local app_id="1"
		local lujing="[ -d "/www/server/panel" ]"
		local panelname="宝塔面板"
		local panelurl="https://www.bt.cn/new/index.html"
		panel_app_install() {
			if [ -f /usr/bin/curl ];then curl -sSO https://download.bt.cn/install/install_panel.sh;else wget -O install_panel.sh https://download.bt.cn/install/install_panel.sh;fi;bash install_panel.sh ed8484bec
		}
		panel_app_manage() {
			bt
		}
		panel_app_uninstall() {
			curl -o bt-uninstall.sh http://download.bt.cn/install/bt-uninstall.sh > /dev/null 2>&1 && chmod +x bt-uninstall.sh && ./bt-uninstall.sh
			chmod +x bt-uninstall.sh
			./bt-uninstall.sh
		}
		install_panel
		  ;;
	2)
		local app_id="2"
		local lujing="[ -d "/www/server/panel" ]"
		local panelname="aapanel"
		local panelurl="https://www.aapanel.com/new/index.html"
		panel_app_install() {
			URL=https://www.aapanel.com/script/install_7.0_en.sh && if [ -f /usr/bin/curl ];then curl -ksSO "$URL" ;else wget --no-check-certificate -O install_7.0_en.sh "$URL";fi;bash install_7.0_en.sh aapanel
		}
		panel_app_manage() {
			bt
		}
		panel_app_uninstall() {
			curl -o bt-uninstall.sh http://download.bt.cn/install/bt-uninstall.sh > /dev/null 2>&1 && chmod +x bt-uninstall.sh && ./bt-uninstall.sh
			chmod +x bt-uninstall.sh
			./bt-uninstall.sh
		}
		install_panel
		  ;;
	3)
		local app_id="3"
		local lujing="command -v 1pctl"
		local panelname="1Panel"
		local panelurl="https://1panel.cn/"
		panel_app_install() {
			install bash
			bash -c "$(curl -sSL https://resource.fit2cloud.com/1panel/package/v2/quick_start.sh)"
		}
		panel_app_manage() {
			1pctl user-info
			1pctl update password
		}
		panel_app_uninstall() {
			1pctl uninstall
		}
		install_panel
		  ;;
	4)
		local docker_name="npm"
		local docker_img="jc21/nginx-proxy-manager:latest"
		local docker_port=81
		builtin_docker_setup 4 --name="$docker_name" \
			-p HOST_PORT:81 \
			-p 80:80 \
			-p 443:443 \
			-v /home/docker/npm/data:/data \
			-v /home/docker/npm/letsencrypt:/etc/letsencrypt \
			--restart=always
		local docker_describe="一个Nginx反向代理工具面板，不支持添加域名访问。"
		local docker_url="官网介绍: https://nginxproxymanager.com/"
		local docker_use="echo \"初始用户名: admin@example.com\""
		local docker_passwd="echo \"初始密码: changeme\""
		docker_app
		  ;;
	5)
		builtin_docker_setup 5
		local docker_name="openlist"
		local docker_img="openlistteam/openlist:latest-aria2"
		local docker_port=5244
		docker_rum() {
			mkdir -p /home/docker/openlist
			chmod -R 777 /home/docker/openlist
			docker run -d \
				--restart=always \
				-v /home/docker/openlist:/opt/openlist/data \
				-p ${docker_port}:5244 \
				-e PUID=0 \
				-e PGID=0 \
				-e UMASK=022 \
				--name="openlist" \
				openlistteam/openlist:latest-aria2
		}
		local docker_describe="一个支持多种存储，支持网页浏览和 WebDAV 的文件列表程序，由 gin 和 Solidjs 驱动"
		local docker_url="官网介绍: ${gh_https_url}github.com/OpenListTeam/OpenList"
		local docker_use="docker exec openlist ./openlist admin random"
		docker_app
		  ;;
	6)
		builtin_docker_setup 6
		local docker_name="webtop-ubuntu"
		local docker_img="lscr.io/linuxserver/webtop:ubuntu-kde"
		local docker_port=3006
		docker_rum() {
			read -e -p "设置登录用户名: " admin
			read -e -p "设置登录用户密码: " admin_password
			docker run -d \
			  --name=webtop-ubuntu \
			  --security-opt seccomp=unconfined \
			  -e PUID=1000 \
			  -e PGID=1000 \
			  -e TZ=Etc/UTC \
			  -e SUBFOLDER=/ \
			  -e TITLE=Webtop \
			  -e CUSTOM_USER=${admin} \
			  -e PASSWORD=${admin_password} \
			  -p ${docker_port}:3000 \
			  -v /home/docker/webtop/data:/config \
			  -v /var/run/docker.sock:/var/run/docker.sock \
			  --shm-size="1gb" \
			  --restart=always \
			  lscr.io/linuxserver/webtop:ubuntu-kde
		}
		local docker_describe="webtop基于Ubuntu的容器。若IP无法访问，请添加域名访问。"
		local docker_url="官网介绍: https://docs.linuxserver.io/images/docker-webtop/"
		local app_size="2"
		docker_app
		  ;;
	7)
		clear
		send_stats "搭建哪吒"
		local app_id="7"
		local docker_name="nezha-dashboard"
		local docker_port=8008
		while true; do
			check_docker_app
			check_docker_image_update $docker_name
			clear
			echo -e "哪吒监控 $check_docker $update_status"
			echo "开源、轻量、易用的服务器监控与运维工具"
			echo "官网搭建文档: https://nezha.wiki/guide/dashboard.html"
			if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "$docker_name"; then
				local docker_port=$(docker port $docker_name | awk -F'[:]' '/->/ {print $NF}' | uniq)
				check_docker_app_ip
			fi
			echo ""
			echo "------------------------"
			echo "1. 使用"
			echo "------------------------"
			echo "0. 返回上一级选单"
			echo "------------------------"
			read -e -p "输入你的选择: " choice
			case $choice in
				1)
					check_disk_space 1
					install unzip jq
					install_docker
					curl -sL ${gh_proxy}raw.githubusercontent.com/nezhahq/scripts/refs/heads/main/install.sh -o nezha.sh && chmod +x nezha.sh && ./nezha.sh
					local docker_port=$(docker port $docker_name | awk -F'[:]' '/->/ {print $NF}' | uniq)
					check_docker_app_ip
					;;
				*)
					break
					;;
			esac
			break_end
		done
		  ;;
	8)
		builtin_docker_setup 8
		local docker_name="qbittorrent"
		local docker_img="lscr.io/linuxserver/qbittorrent:latest"
		local docker_port=8081
		docker_rum() {
			docker run -d \
			  --name=qbittorrent \
			  -e PUID=1000 \
			  -e PGID=1000 \
			  -e TZ=Etc/UTC \
			  -e WEBUI_PORT=${docker_port} \
			  -e TORRENTING_PORT=56881 \
			  -p ${docker_port}:${docker_port} \
			  -p 56881:56881 \
			  -p 56881:56881/udp \
			  -v /home/docker/qbittorrent/config:/config \
			  -v /home/docker/qbittorrent/downloads:/downloads \
			  --restart=always \
			  lscr.io/linuxserver/qbittorrent:latest
		}
		local docker_describe="qbittorrent离线BT磁力下载服务"
		local docker_url="官网介绍: https://hub.docker.com/r/linuxserver/qbittorrent"
		local docker_use="sleep 3"
		local docker_passwd="docker logs qbittorrent"
		docker_app
		  ;;
	9)
		send_stats "搭建邮局"
		clear
		install telnet
		local app_id="9"
		local docker_name=“mailserver”
		while true; do
			check_docker_app
			check_docker_image_update $docker_name
			clear
			echo -e "邮局服务 $check_docker $update_status"
			echo "poste.io 是一个开源的邮件服务器解决方案，"
			echo "视频介绍: https://www.bilibili.com/video/BV1wv421C71t?t=0.1"
			echo ""
			echo "端口检测"
			port=25
			timeout=3
			if echo "quit" | timeout $timeout telnet smtp.qq.com $port | grep 'Connected'; then
			  echo -e "${gl_lv}端口 $port 当前可用${gl_bai}"
			else
			  echo -e "${gl_hong}端口 $port 当前不可用${gl_bai}"
			fi
			echo ""
			if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "$docker_name"; then
				yuming=$(cat /home/docker/mail.txt)
				echo "访问地址: "
				echo "https://$yuming"
			fi
			echo "------------------------"
			echo "1. 安装           2. 更新           3. 卸载"
			echo "------------------------"
			echo "0. 返回上一级选单"
			echo "------------------------"
			read -e -p "输入你的选择: " choice
			case $choice in
				1)
					setup_docker_dir
					check_disk_space 2 /home/docker
					read -e -p "请设置邮箱域名 例如 mail.yuming.com : " yuming
					mkdir -p /home/docker
					echo "$yuming" > /home/docker/mail.txt
					echo "------------------------"
					ip_address
					echo "先解析这些DNS记录"
					echo "A           mail            $ipv4_address"
					echo "CNAME       imap            $yuming"
					echo "CNAME       pop             $yuming"
					echo "CNAME       smtp            $yuming"
					echo "MX          @               $yuming"
					echo "TXT         @               v=spf1 mx ~all"
					echo "TXT         ?               ?"
					echo ""
					echo "------------------------"
					echo "按任意键继续..."
					read -n 1 -s -r -p ""
					install jq
					install_docker
					docker run \
						--net=host \
						-e TZ=Europe/Prague \
						-v /home/docker/mail:/data \
						--name "mailserver" \
						-h "$yuming" \
						--restart=always \
						-d analogic/poste.io
					add_app_id || return 1
					clear
					echo "poste.io已经安装完成"
					echo "------------------------"
					echo "您可以使用以下地址访问poste.io:"
					echo "https://$yuming"
					echo ""
					;;
				2)
					docker rm -f mailserver
					docker rmi -f analogic/poste.i
					yuming=$(cat /home/docker/mail.txt)
					docker run \
						--net=host \
						-e TZ=Europe/Prague \
						-v /home/docker/mail:/data \
						--name "mailserver" \
						-h "$yuming" \
						--restart=always \
						-d analogic/poste.i
					add_app_id || return 1
					clear
					echo "poste.io已经安装完成"
					echo "------------------------"
					echo "您可以使用以下地址访问poste.io:"
					echo "https://$yuming"
					echo ""
					;;
				3)
					docker rm -f mailserver
					docker rmi -f analogic/poste.io
					rm /home/docker/mail.txt
					rm -rf /home/docker/mail
					remove_app_id || return 1
					echo "应用已卸载"
					;;
				*)
					break
					;;
			esac
			break_end
		done
		  ;;
	10)
		local app_id="10"
		local app_name="Rocket.Chat聊天系统"
		local app_text="Rocket.Chat 是一个开源的团队通讯平台，支持实时聊天、音视频通话、文件共享等多种功能，"
		local app_url="官方介绍: https://www.rocket.chat/"
		local docker_name="rocketchat"
		local docker_port="3897"
		local app_size="2"
		docker_app_install() {
			docker run --name db -d --restart=always \
				-v /home/docker/mongo/dump:/dump \
				mongo:latest --replSet rs5 --oplogSize 256
			sleep 1
			docker exec db mongosh --eval "printjson(rs.initiate())"
			sleep 5
			docker run --name rocketchat --restart=always -p ${docker_port}:3000 --link db --env ROOT_URL=http://localhost --env MONGO_OPLOG_URL=mongodb://db:27017/rs5 -d rocket.chat
			clear
			ip_address
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			docker rm -f rocketchat
			docker rmi -f rocket.chat:latest
			docker run --name rocketchat --restart=always -p ${docker_port}:3000 --link db --env ROOT_URL=http://localhost --env MONGO_OPLOG_URL=mongodb://db:27017/rs5 -d rocket.chat
			clear
			ip_address
			echo "rocket.chat已经安装完成"
			check_docker_app_ip
		}
		docker_app_uninstall() {
			docker rm -f rocketchat
			docker rmi -f rocket.chat
			docker rm -f db
			docker rmi -f mongo:latest
			rm -rf /home/docker/mongo
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	11)
		local docker_name="zentao-server"
		local docker_img="idoop/zentao:latest"
		local docker_port=82
		builtin_docker_setup 11 -p HOST_PORT:80 \
			-e ADMINER_USER="root" -e ADMINER_PASSWD="password" \
			-e BIND_ADDRESS="false" \
			-v /home/docker/zentao-server/:/opt/zbox/ \
			--add-host smtp.exmail.qq.com:163.177.90.125 \
			--name "$docker_name" \
			--restart=always
		local docker_describe="禅道是通用的项目管理软件"
		local docker_url="官网介绍: https://www.zentao.net/"
		local docker_use="echo \"初始用户名: admin\""
		local docker_passwd="echo \"初始密码: 123456\""
		local app_size="2"
		docker_app
		  ;;
	12)
		local docker_name="qinglong"
		local docker_img="whyour/qinglong:latest"
		local docker_port=5700
		builtin_docker_setup 12 -v /home/docker/qinglong/data:/ql/data \
			-p HOST_PORT:5700 \
			--name "$docker_name" \
			--hostname "$docker_name" \
			--restart=always
		local docker_describe="青龙面板是一个定时任务管理平台"
		local docker_url="官网介绍: ${gh_proxy}github.com/whyour/qinglong"
		docker_app
		  ;;
	13)
		local app_id="13"
		local app_name="cloudreve网盘"
		local app_text="cloudreve是一个支持多家云存储的网盘系统"
		local app_url="视频介绍: https://www.bilibili.com/video/BV13F4m1c7h7?t=0.1"
		local docker_name="cloudreve"
		local docker_port="5212"
		local app_size="2"
		docker_app_install() {
			cd /home/ && mkdir -p docker/cloud && cd docker/cloud && mkdir temp_data && mkdir -vp cloudreve/{uploads,avatar} && touch cloudreve/conf.ini && touch cloudreve/cloudreve.db && mkdir -p aria2/config && mkdir -p data/aria2 && chmod -R 777 data/aria2
			curl -o /home/docker/cloud/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/cloudreve-docker-compose.yml
			sed -i "s/5212:5212/${docker_port}:5212/g" /home/docker/cloud/docker-compose.yml
			cd /home/docker/cloud/
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/cloud/ && docker compose down --rmi all
			cd /home/docker/cloud/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd /home/docker/cloud/ && docker compose down --rmi all
			rm -rf /home/docker/cloud
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	14)
		local docker_name="easyimage"
		local docker_img="ddsderek/easyimage:latest"
		local docker_port=8014
		builtin_docker_setup 14 --name "$docker_name" \
			-p HOST_PORT:80 \
			-e TZ=Asia/Shanghai \
			-e PUID=1000 \
			-e PGID=1000 \
			-v /home/docker/easyimage/config:/app/web/config \
			-v /home/docker/easyimage/i:/app/web/i \
			--restart=always
		local docker_describe="简单图床是一个简单的图床程序"
		local docker_url="官网介绍: ${gh_proxy}github.com/icret/EasyImages2.0"
		docker_app
		  ;;
	15)
		local docker_name="emby"
		local docker_img="linuxserver/emby:latest"
		local docker_port=8015
		builtin_docker_setup 15 --name="$docker_name" --restart=always \
			-v /home/docker/emby/config:/config \
			-v /home/docker/emby/share1:/mnt/share1 \
			-v /home/docker/emby/share2:/mnt/share2 \
			-v /mnt/notify:/mnt/notify \
			-p HOST_PORT:8096 \
			-e UID=1000 -e GID=100 -e GIDLIST=100
		local docker_describe="emby是一个主从式架构的媒体服务器软件，可以用来整理服务器上的视频和音频，并将音频和视频流式传输到客户端设备"
		local docker_url="官网介绍: https://emby.media/"
		docker_app
		  ;;
	16)
		local docker_name="looking-glass"
		local docker_img="wikihostinc/looking-glass-server"
		local docker_port=8016
		builtin_docker_setup 16 --name "$docker_name" --restart=always -p HOST_PORT:80
		local docker_describe="Speedtest测速面板是一个VPS网速测试工具，多项测试功能，还可以实时监控VPS进出站流量"
		local docker_url="官网介绍: ${gh_proxy}github.com/wikihost-opensource/als"
		docker_app
		  ;;
	17)
		local docker_name="adguardhome"
		local docker_img="adguard/adguardhome"
		local docker_port=8017
		builtin_docker_setup 17 --name "$docker_name" \
			-v /home/docker/adguardhome/work:/opt/adguardhome/work \
			-v /home/docker/adguardhome/conf:/opt/adguardhome/conf \
			-p 53:53/tcp \
			-p 53:53/udp \
			-p HOST_PORT:3000/tcp \
			--restart=always
		local docker_describe="AdGuardHome是一款全网广告拦截与反跟踪软件，未来将不止是一个DNS服务器。"
		local docker_url="官网介绍: https://hub.docker.com/r/adguard/adguardhome"
		docker_app
		  ;;
	18)
		local docker_name="onlyoffice"
		local docker_img="onlyoffice/documentserver"
		local docker_port=8018
		builtin_docker_setup 18 -p HOST_PORT:80 \
			--restart=always \
			--name "$docker_name" \
			-v /home/docker/onlyoffice/DocumentServer/logs:/var/log/onlyoffice  \
			-v /home/docker/onlyoffice/DocumentServer/data:/var/www/onlyoffice/Data
		local docker_describe="onlyoffice是一款开源的在线office工具，太强大了！"
		local docker_url="官网介绍: https://www.onlyoffice.com/"
		local app_size="2"
		docker_app
		  ;;
	19)
		send_stats "搭建雷池"
		local app_id="19"
		local docker_name=safeline-mgt
		local docker_port=9443
		while true; do
			check_docker_app
			clear
			echo -e "雷池服务 $check_docker"
			echo "雷池是长亭科技开发的WAF站点防火墙程序面板，可以反代站点进行自动化防御"
			echo "视频介绍: https://www.bilibili.com/video/BV1mZ421T74c?t=0.1"
			if docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q "$docker_name"; then
				check_docker_app_ip
			fi
			echo ""
			echo "------------------------"
			echo "1. 安装           2. 更新           3. 重置密码           4. 卸载"
			echo "------------------------"
			echo "0. 返回上一级选单"
			echo "------------------------"
			read -e -p "输入你的选择: " choice
			case $choice in
				1)
					install_docker
					check_disk_space 5
					bash -c "$(curl -fsSLk https://waf-ce.chaitin.cn/release/latest/setup.sh)"
					add_app_id || return 1
					clear
					echo "雷池WAF面板已经安装完成"
					check_docker_app_ip
					docker exec safeline-mgt resetadmin
					;;
				2)
					bash -c "$(curl -fsSLk https://waf-ce.chaitin.cn/release/latest/upgrade.sh)"
					docker rmi $(docker images | grep "safeline" | grep "none" | awk '{print $3}')
					echo ""
					add_app_id || return 1
					clear
					echo "雷池WAF面板已经更新完成"
					check_docker_app_ip
					;;
				3)
					docker exec safeline-mgt resetadmin
					;;
				4)
					cd /data/safeline
					docker compose down --rmi all
					remove_app_id || return 1
					echo "如果你是默认安装目录那现在项目已经卸载。如果你是自定义安装目录你需要到安装目录下自行执行:"
					echo "docker compose down && docker compose down --rmi all"
					;;
				*)
					break
					;;
			esac
			break_end
		done
		  ;;
	20)
		local docker_name="portainer"
		local docker_img="portainer/portainer"
		local docker_port=8020
		builtin_docker_setup 20 --name "$docker_name" \
			-p HOST_PORT:9000 \
			-v /var/run/docker.sock:/var/run/docker.sock \
			-v /home/docker/portainer:/data \
			--restart=always
		local docker_describe="portainer是一个轻量级的docker容器管理面板"
		local docker_url="官网介绍: https://www.portainer.io/"
		docker_app
		  ;;
	21)
		local docker_name="vscode-web"
		local docker_img="codercom/code-server"
		local docker_port=8021
		builtin_docker_setup 21 -p HOST_PORT:8080 -v /home/docker/vscode-web:/home/coder/.local/share/code-server --name "$docker_name" --restart=always
		local docker_describe="VScode是一款强大的在线代码编写工具"
		local docker_url="官网介绍: ${gh_proxy}github.com/coder/code-server"
		local docker_use="sleep 3"
		local docker_passwd="docker exec vscode-web cat /home/coder/.config/code-server/config.yaml"
		docker_app
		  ;;
	22)
		local docker_name="uptime-kuma"
		local docker_img="louislam/uptime-kuma:latest"
		local docker_port=8022
		builtin_docker_setup 22 --name="$docker_name" \
			-p HOST_PORT:3001 \
			-v /home/docker/uptime-kuma/uptime-kuma-data:/app/data \
			--restart=always
		local docker_describe="Uptime Kuma 易于使用的自托管监控工具"
		local docker_url="官网介绍: ${gh_proxy}github.com/louislam/uptime-kuma"
		docker_app
		  ;;
	23)
		local docker_name="memos"
		local docker_img="neosmemo/memos:stable"
		local docker_port=8023
		builtin_docker_setup 23 --name "$docker_name" -p HOST_PORT:5230 -v /home/docker/memos:/var/opt/memos --restart=always
		local docker_describe="Memos是一款轻量级、自托管的备忘录中心"
		local docker_url="官网介绍: ${gh_proxy}github.com/usememos/memos"
		docker_app
		  ;;
	24)
		builtin_docker_setup 24
		local docker_name="webtop"
		local docker_img="lscr.io/linuxserver/webtop:latest"
		local docker_port=8024
		docker_rum() {
			read -e -p "设置登录用户名: " admin
			read -e -p "设置登录用户密码: " admin_password
			docker run -d \
			  --name=webtop \
			  --security-opt seccomp=unconfined \
			  -e PUID=1000 \
			  -e PGID=1000 \
			  -e TZ=Etc/UTC \
			  -e SUBFOLDER=/ \
			  -e TITLE=Webtop \
			  -e CUSTOM_USER=${admin} \
			  -e PASSWORD=${admin_password} \
			  -e LC_ALL=zh_CN.UTF-8 \
			  -e DOCKER_MODS=linuxserver/mods:universal-package-install \
			  -e INSTALL_PACKAGES=font-noto-cjk \
			  -p ${docker_port}:3000 \
			  -v /home/docker/webtop/data:/config \
			  -v /var/run/docker.sock:/var/run/docker.sock \
			  --shm-size="1gb" \
			  --restart=always \
			  lscr.io/linuxserver/webtop:latest
		}
		local docker_describe="webtop基于Alpine的中文版容器。若IP无法访问，请添加域名访问。"
		local docker_url="官网介绍: https://docs.linuxserver.io/images/docker-webtop/"
		local app_size="2"
		docker_app
		  ;;
	25)
		builtin_docker_setup 25
		local docker_name="nextcloud"
		local docker_img="nextcloud:latest"
		local docker_port=8025
		local rootpasswd=$(< /dev/urandom tr -dc _A-Z-a-z-0-9 | head -c16)
		docker_rum() {
			docker run -d --name nextcloud --restart=always -p ${docker_port}:80 -v /home/docker/nextcloud:/var/www/html -e NEXTCLOUD_ADMIN_USER=nextcloud -e NEXTCLOUD_ADMIN_PASSWORD=$rootpasswd nextcloud
		}
		local docker_describe="Nextcloud拥有超过 400,000 个部署，是您可以下载的最受欢迎的本地内容协作平台"
		local docker_url="官网介绍: https://nextcloud.com/"
		local docker_use="echo \"账号: nextcloud  密码: $rootpasswd\""
		local app_size="3"
		docker_app
		  ;;
	26)
		builtin_docker_setup 26
		local docker_name="qd"
		local docker_img="qdtoday/qd:latest"
		local docker_port=8026
		docker_rum() {
			docker run -d --name qd -p ${docker_port}:80 -v /home/docker/qd/config:/usr/src/app/config qdtoday/qd
		}
		local docker_describe="QD-Today是一个HTTP请求定时任务自动执行框架"
		local docker_url="官网介绍: https://qd-today.github.io/qd/zh_CN/"
		docker_app
		  ;;
	27)
		builtin_docker_setup 27
		local docker_name="dockge"
		local docker_img="louislam/dockge:latest"
		local docker_port=8027
		docker_rum() {
			docker run -d --name dockge --restart=always -p ${docker_port}:5001 -v /var/run/docker.sock:/var/run/docker.sock -v /home/docker/dockge/data:/app/data -v  /home/docker/dockge/stacks:/home/docker/dockge/stacks -e DOCKGE_STACKS_DIR=/home/docker/dockge/stacks louislam/dockge
		}
		local docker_describe="dockge是一个可视化的docker-compose容器管理面板"
		local docker_url="官网介绍: ${gh_proxy}github.com/louislam/dockge"
		docker_app
		  ;;
	28)
		local docker_name="speedtest"
		local docker_img="ghcr.io/librespeed/speedtest"
		local docker_port=8028
		builtin_docker_setup 28 -p HOST_PORT:8080 --name "$docker_name" --restart=always
		local docker_describe="librespeed是用Javascript实现的轻量级速度测试工具，即开即用"
		local docker_url="官网介绍: ${gh_proxy}github.com/librespeed/speedtest"
		docker_app
		  ;;
	29)
		local docker_name="searxng"
		local docker_img="searxng/searxng"
		local docker_port=8029
		builtin_docker_setup 29 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:8080 \
			-v "/home/docker/searxng:/etc/searxng"
		local docker_describe="searxng是一个私有且隐私的搜索引擎站点"
		local docker_url="官网介绍: https://hub.docker.com/r/alandoyle/searxng"
		docker_app
		  ;;
	30)
		builtin_docker_setup 30
		local docker_name="photoprism"
		local docker_img="photoprism/photoprism:latest"
		local docker_port=8030
		local rootpasswd=$(< /dev/urandom tr -dc _A-Z-a-z-0-9 | head -c16)
		docker_rum() {
			docker run -d \
				--name photoprism \
				--restart=always \
				--security-opt seccomp=unconfined \
				--security-opt apparmor=unconfined \
				-p ${docker_port}:2342 \
				-e PHOTOPRISM_UPLOAD_NSFW="true" \
				-e PHOTOPRISM_ADMIN_PASSWORD="$rootpasswd" \
				-v /home/docker/photoprism/storage:/photoprism/storage \
				-v /home/docker/photoprism/Pictures:/photoprism/originals \
				photoprism/photoprism
		}
		local docker_describe="photoprism非常强大的私有相册系统"
		local docker_url="官网介绍: https://www.photoprism.app/"
		local docker_use="echo \"账号: admin  密码: $rootpasswd\""
		docker_app
		  ;;
	31)
		local docker_name="s-pdf"
		local docker_img="frooodle/s-pdf:latest"
		local docker_port=8031
		builtin_docker_setup 31 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:8080 \
			-v /home/docker/s-pdf/trainingData:/usr/share/tesseract-ocr/5/tessdata \
			-v /home/docker/s-pdf/extraConfigs:/configs \
			-v /home/docker/s-pdf/logs:/logs \
			-e DOCKER_ENABLE_SECURITY=false
		local docker_describe="这是一个强大的本地托管基于 Web 的 PDF 操作工具，使用 docker，允许您对 PDF 文件执行各种操作，例如拆分合并、转换、重新组织、添加图像、旋转、压缩等。"
		local docker_url="官网介绍: ${gh_proxy}github.com/Stirling-Tools/Stirling-PDF"
		docker_app
		  ;;
	32)
		local docker_name="drawio"
		local docker_img="jgraph/drawio"
		local docker_port=8032
		builtin_docker_setup 32 --restart=always --name "$docker_name" -p HOST_PORT:8080 -v /home/docker/drawio:/var/lib/drawio
		local docker_describe="这是一个强大图表绘制软件。思维导图，拓扑图，流程图，都能画"
		local docker_url="官网介绍: https://www.drawio.com/"
		docker_app
		  ;;
	33)
		local docker_name="sun-panel"
		local docker_img="hslr/sun-panel"
		local docker_port=8033
		builtin_docker_setup 33 --restart=always -p HOST_PORT:3002 \
			-v /home/docker/sun-panel/conf:/app/conf \
			-v /home/docker/sun-panel/uploads:/app/uploads \
			-v /home/docker/sun-panel/database:/app/database \
			--name "$docker_name"
		local docker_describe="Sun-Panel服务器、NAS导航面板、Homepage、浏览器首页"
		local docker_url="官网介绍: https://doc.sun-panel.top/zh_cn/"
		local docker_use="echo \"账号: admin@sun.cc  密码: 12345678\""
		docker_app
		  ;;
	34)
		local docker_name="pingvin-share"
		local docker_img="stonith404/pingvin-share"
		local docker_port=8034
		builtin_docker_setup 34 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:3000 \
			-v /home/docker/pingvin-share/data:/opt/app/backend/data
		local docker_describe="Pingvin Share 是一个可自建的文件分享平台，是 WeTransfer 的一个替代品"
		local docker_url="官网介绍: ${gh_proxy}github.com/stonith404/pingvin-share"
		docker_app
		  ;;
	35)
		local docker_name="moments"
		local docker_img="kingwrcy/moments:latest"
		local docker_port=8035
		builtin_docker_setup 35 --restart=always \
			-p HOST_PORT:3000 \
			-v /home/docker/moments/data:/app/data \
			-v /etc/localtime:/etc/localtime:ro \
			-v /etc/timezone:/etc/timezone:ro \
			--name "$docker_name"
		local docker_describe="极简朋友圈，高仿微信朋友圈，记录你的美好生活"
		local docker_url="官网介绍: ${gh_proxy}github.com/kingwrcy/moments?tab=readme-ov-file"
		local docker_use="echo \"账号: admin  密码: a123456\""
		docker_app
		  ;;
	36)
		builtin_docker_setup 36
		local docker_name="lobe-chat"
		local docker_img="lobehub/lobe-chat:latest"
		local docker_port=8036
		docker_rum() {
			docker run -d -p ${docker_port}:3210 \
				--name lobe-chat \
				--restart=always \
				lobehub/lobe-chat
		}
		local docker_describe="LobeChat聚合市面上主流的AI大模型，ChatGPT/Claude/Gemini/Groq/Ollama"
		local docker_url="官网介绍: ${gh_proxy}github.com/lobehub/lobe-chat"
		local app_size="2"
		docker_app
		  ;;
	37)
		local docker_name="myip"
		local docker_img="jason5ng32/myip:latest"
		local docker_port=8037
		builtin_docker_setup 37 -p HOST_PORT:18966 --name "$docker_name"
		local docker_describe="是一个多功能IP工具箱，可以查看自己IP信息及连通性，用网页面板呈现"
		local docker_url="官网介绍: ${gh_proxy}github.com/jason5ng32/MyIP/blob/main/README_ZH.md"
		docker_app
		  ;;
	38)
		send_stats "小雅全家桶"
		clear
		install_docker
		check_disk_space 1
		bash -c "$(curl --insecure -fsSL https://ddsrem.com/xiaoya_install.sh)"
		  ;;
	39)
		if [ ! -d /home/docker/bililive-go/ ]; then
			mkdir -p /home/docker/bililive-go/ > /dev/null 2>&1
			wget -O /home/docker/bililive-go/config.yml ${gh_proxy}raw.githubusercontent.com/hr3lxphr6j/bililive-go/master/config.yml > /dev/null 2>&1
		fi
		builtin_docker_setup 39
		local docker_name="bililive-go"
		local docker_img="chigusa/bililive-go"
		local docker_port=8039
		docker_rum() {
			docker run --restart=always --name bililive-go -v /home/docker/bililive-go/config.yml:/etc/bililive-go/config.yml -v /home/docker/bililive-go/Videos:/srv/bililive -p ${docker_port}:8080 -d chigusa/bililive-go
		}
		local docker_describe="Bililive-go是一个支持多种直播平台的直播录制工具"
		local docker_url="官网介绍: ${gh_proxy}github.com/hr3lxphr6j/bililive-go"
		docker_app
		  ;;
	40)
		local docker_name="webssh"
		local docker_img="jrohy/webssh"
		local docker_port=8040
		builtin_docker_setup 40 -p HOST_PORT:5032 --restart=always --name "$docker_name" -e TZ=Asia/Shanghai
		local docker_describe="简易在线ssh连接工具和sftp工具"
		local docker_url="官网介绍: ${gh_proxy}github.com/Jrohy/webssh"
		docker_app
		  ;;
	41)
		local app_id="41"
		local lujing="[ -d "/www/server/panel" ]"
		local panelname="AcePanel 原耗子面板"
		local panelurl="官方地址: ${gh_proxy}github.com/acepanel/panel"
		panel_app_install() {
			cd ~
			bash <(curl -sSLm 10 https://dl.acepanel.net/helper.sh)
		}
		panel_app_manage() {
			acepanel help
		}
		panel_app_uninstall() {
			cd ~
			bash <(curl -sSLm 10 https://dl.acepanel.net/helper.sh)
		}
		install_panel
		  ;;
	42)
		builtin_docker_setup 42
		local docker_name="nexterm"
		local docker_img="germannewsmaker/nexterm:latest"
		local docker_port=8042
		docker_rum() {
			ENCRYPTION_KEY=$(openssl rand -hex 32)
			docker run -d \
			  --name nexterm \
			  -e ENCRYPTION_KEY=${ENCRYPTION_KEY} \
			  -p ${docker_port}:6989 \
			  -v /home/docker/nexterm:/app/data \
			  --restart=always \
			  germannewsmaker/nexterm:latest
		}
		local docker_describe="nexterm是一款强大的在线SSH/VNC/RDP连接工具。"
		local docker_url="官网介绍: ${gh_proxy}github.com/gnmyt/Nexterm"
		docker_app
		  ;;
	43)
		builtin_docker_setup 43
		local docker_name="hbbs"
		local docker_img="rustdesk/rustdesk-server"
		local docker_port=0000
		docker_rum() {
			docker run --name hbbs -v /home/docker/hbbs/data:/root -td --net=host --restart=always rustdesk/rustdesk-server hbbs
		}
		local docker_describe="rustdesk开源的远程桌面(服务端)，类似自己的向日葵私服。"
		local docker_url="官网介绍: https://rustdesk.com/zh-cn/"
		local docker_use="docker logs hbbs"
		local docker_passwd="echo \"把你的IP和key记录下，会在远程桌面客户端中用到。去44选项装中继端吧！\""
		docker_app
		  ;;
	44)
		builtin_docker_setup 44
		local docker_name="hbbr"
		local docker_img="rustdesk/rustdesk-server"
		local docker_port=0000
		docker_rum() {
			docker run --name hbbr -v /home/docker/hbbr/data:/root -td --net=host --restart=always rustdesk/rustdesk-server hbbr
		}
		local docker_describe="rustdesk开源的远程桌面(中继端)，类似自己的向日葵私服。"
		local docker_url="官网介绍: https://rustdesk.com/zh-cn/"
		local docker_use="echo \"前往官网下载远程桌面的客户端: https://rustdesk.com/zh-cn/\""
		docker_app
		  ;;
	45)
		local docker_name="registry"
		local docker_img="registry:2"
		local docker_port=8045
		builtin_docker_setup 45 -p HOST_PORT:5000 \
			--name "$docker_name" \
			-v /home/docker/registry:/var/lib/registry \
			-e REGISTRY_PROXY_REMOTEURL=https://registry-1.docker.io \
			--restart=always
		local docker_describe="Docker Registry 是一个用于存储和分发 Docker 镜像的服务。"
		local docker_url="官网介绍: https://hub.docker.com/_/registry"
		local app_size="2"
		docker_app
		  ;;
	46)
		local docker_name="ghproxy"
		local docker_img="wjqserver/ghproxy:latest"
		local docker_port=8046
		builtin_docker_setup 46 --name "$docker_name" --restart=always -p HOST_PORT:8080 -v /home/docker/ghproxy/config:/data/ghproxy/config
		local docker_describe="使用Go实现的GHProxy，用于加速部分地区Github仓库的拉取。"
		local docker_url="官网介绍: ${gh_https_url}github.com/WJQSERVER-STUDIO/ghproxy"
		docker_app
		  ;;
	47)
		local app_id="47"
		local app_name="普罗米修斯监控"
		local app_text="Prometheus+Grafana企业级监控系统"
		local app_url="官网介绍: https://prometheus.io"
		local docker_name="grafana"
		local docker_port="8047"
		local app_size="2"
		docker_app_install() {
			prometheus_install
			clear
			ip_address
			echo "已经安装完成"
			check_docker_app_ip
			echo "初始用户名密码均为: admin"
		}
		docker_app_update() {
			docker rm -f node-exporter prometheus grafana
			docker rmi -f prom/node-exporter
			docker rmi -f prom/prometheus:latest
			docker rmi -f grafana/grafana:latest
			docker_app_install
		}
		docker_app_uninstall() {
			docker rm -f node-exporter prometheus grafana
			docker rmi -f prom/node-exporter
			docker rmi -f prom/prometheus:latest
			docker rmi -f grafana/grafana:latest
			rm -rf /home/docker/monitoring
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	48)
		local docker_name="node-exporter"
		local docker_img="prom/node-exporter"
		local docker_port=8048
		builtin_docker_setup 48 --name="$docker_name" \
			-p HOST_PORT:9100 \
			--restart=always
		local docker_describe="这是一个普罗米修斯的主机数据采集组件，请部署在被监控主机上。"
		local docker_url="官网介绍: ${gh_https_url}github.com/prometheus/node_exporter"
		docker_app
		  ;;
	49)
		builtin_docker_setup 49
		local docker_name="cadvisor"
		local docker_img="gcr.io/cadvisor/cadvisor:latest"
		local docker_port=8049
		docker_rum() {
			docker run -d \
				--name=cadvisor \
				--restart=always \
				-p ${docker_port}:8080 \
				--volume=/:/rootfs:ro \
				--volume=/var/run:/var/run:rw \
				--volume=/sys:/sys:ro \
				--volume=/var/lib/docker/:/var/lib/docker:ro \
				gcr.io/cadvisor/cadvisor:latest \
				-housekeeping_interval=10s \
				-docker_only=true
		}
		local docker_describe="这是一个普罗米修斯的容器数据采集组件，请部署在被监控主机上。"
		local docker_url="官网介绍: ${gh_https_url}github.com/google/cadvisor"
		docker_app
		  ;;
	50)
		local docker_name="changedetection"
		local docker_img="dgtlmoon/changedetection.io:latest"
		local docker_port=8050
		builtin_docker_setup 50 --restart=always -p HOST_PORT:5000 \
			-v /home/docker/datastore:/datastore \
			--name "$docker_name"
		local docker_describe="这是一款网站变化检测、补货监控和通知的小工具"
		local docker_url="官网介绍: ${gh_https_url}github.com/dgtlmoon/changedetection.io"
		docker_app
		  ;;
	51)
		clear
		send_stats "PVE开小鸡"
		check_disk_space 1
		curl -L ${gh_proxy}raw.githubusercontent.com/oneclickvirt/pve/main/scripts/install_pve.sh -o install_pve.sh && chmod +x install_pve.sh && bash install_pve.sh
		  ;;
	52)
		local docker_name="dpanel"
		local docker_img="dpanel/dpanel:lite"
		local docker_port=8052
		builtin_docker_setup 52 --name "$docker_name" --restart=always \
			-p HOST_PORT:8080 -e APP_NAME=dpanel \
			-v /var/run/docker.sock:/var/run/docker.sock \
			-v /home/docker/dpanel:/dpanel
		local docker_describe="Docker可视化面板系统，提供完善的docker管理功能。"
		local docker_url="官网介绍: ${gh_https_url}github.com/donknap/dpanel"
		docker_app
		  ;;
	53)
		local docker_name="ollama"
		local docker_img="ghcr.io/open-webui/open-webui:ollama"
		local docker_port=8053
		builtin_docker_setup 53 -p HOST_PORT:8080 -v /home/docker/ollama:/root/.ollama -v /home/docker/ollama/open-webui:/app/backend/data --name "$docker_name" --restart=always
		local docker_describe="OpenWebUI一款大语言模型网页框架，接入全新的llama3大语言模型"
		local docker_url="官网介绍: ${gh_https_url}github.com/open-webui/open-webui"
		local docker_use="docker exec ollama ollama run llama3.2:1b"
		local app_size="5"
		docker_app
		  ;;
	54)
		local app_id="54"
		local lujing="[ -d "/www/server/panel" ]"
		local panelname="AMH面板"
		local panelurl="官方地址: https://amh.sh/index.htm?amh"
		panel_app_install() {
			cd ~
			wget https://dl.amh.sh/amh.sh && bash amh.sh
		}
		panel_app_manage() {
			panel_app_install
		}
		panel_app_uninstall() {
			panel_app_install
		}
		install_panel
		  ;;
	55)
		frps_panel
		  ;;
	56)
		frpc_panel
		  ;;
	57)
		local docker_name="ollama"
		local docker_img="ghcr.io/open-webui/open-webui:ollama"
		local docker_port=8053
		builtin_docker_setup 57 -p HOST_PORT:8080 -v /home/docker/ollama:/root/.ollama -v /home/docker/ollama/open-webui:/app/backend/data --name "$docker_name" --restart=always
		local docker_describe="OpenWebUI一款大语言模型网页框架，接入全新的DeepSeek R1大语言模型"
		local docker_url="官网介绍: ${gh_https_url}github.com/open-webui/open-webui"
		local docker_use="docker exec ollama ollama run deepseek-r1:1.5b"
		local app_size="5"
		docker_app
		  ;;
	58)
		local app_id="58"
		local app_name="Dify知识库"
		local app_text="是一款开源的大语言模型(LLM) 应用开发平台。自托管训练数据用于AI生成"
		local app_url="官方网站: https://docs.dify.ai/zh-hans"
		local docker_name="docker-nginx-1"
		local docker_port="8058"
		local app_size="3"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/langgenius/dify.git && cd dify/docker && cp .env.example .env
			sed -i "s/^EXPOSE_NGINX_PORT=.*/EXPOSE_NGINX_PORT=${docker_port}/; s/^EXPOSE_NGINX_SSL_PORT=.*/EXPOSE_NGINX_SSL_PORT=8858/" /home/docker/dify/docker/.env
			docker compose up -d
			chown -R 1001:1001 /home/docker/dify/docker/volumes/app/storage
			chmod -R 755 /home/docker/dify/docker/volumes/app/storage
			docker compose down
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/dify/docker/ && docker compose down --rmi all
			cd  /home/docker/dify/
			git pull ${gh_proxy}github.com/langgenius/dify.git main > /dev/null 2>&1
			sed -i 's/^EXPOSE_NGINX_PORT=.*/EXPOSE_NGINX_PORT=8058/; s/^EXPOSE_NGINX_SSL_PORT=.*/EXPOSE_NGINX_SSL_PORT=8858/' /home/docker/dify/docker/.env
			cd  /home/docker/dify/docker/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/dify/docker/ && docker compose down --rmi all
			rm -rf /home/docker/dify
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	59)
		local app_id="59"
		local app_name="NewAPI"
		local app_text="新一代大模型网关与AI资产管理系统"
		local app_url="官方网站: ${gh_https_url}github.com/Calcium-Ion/new-api"
		local docker_name="new-api"
		local docker_port="8059"
		local app_size="3"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/Calcium-Ion/new-api.git && cd new-api
			sed -i -e "s/- \"3000:3000\"/- \"${docker_port}:3000\"/g" \
				   -e 's/container_name: redis/container_name: redis-new-api/g' \
				   -e 's/container_name: mysql/container_name: mysql-new-api/g' \
				   docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/new-api/ && docker compose down --rmi all
			cd  /home/docker/new-api/
			git pull ${gh_proxy}github.com/Calcium-Ion/new-api.git main > /dev/null 2>&1
			sed -i -e "s/- \"3000:3000\"/- \"${docker_port}:3000\"/g" \
				   -e 's/container_name: redis/container_name: redis-new-api/g' \
				   -e 's/container_name: mysql/container_name: mysql-new-api/g' \
				   docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_uninstall() {
			cd  /home/docker/new-api/ && docker compose down --rmi all
			rm -rf /home/docker/new-api
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	60)
		local app_id="60"
		local app_name="JumpServer开源堡垒机"
		local app_text="开源特权访问管理 (PAM) 工具，使用自定义 HTTP 端口；域名反代需将域名加入 /opt/jumpserver/config/config.txt 的 DOMAINS"
		local app_url="官方介绍: ${gh_https_url}github.com/jumpserver/jumpserver"
		local docker_name="jms_web"
		local docker_port="8060"
		local app_size="2"
		docker_app_install() {
			local jms_version="v4.10.19"
			# GitHub 官方发布资产的 SHA256 digest。
			local jms_sha256="3a9fb2b5256ae60eff1340cca24a1546157d09fc174244b342f38e4117418f87"
			local jms_dir="/opt/jumpserver-installer-${jms_version}"
			local jms_config="/opt/jumpserver/config/config.txt"
			local jms_archive="jumpserver-installer-${jms_version}.tar.gz"
			local jms_url="${gh_proxy}github.com/jumpserver/installer/releases/download/${jms_version}"
			local jms_tmp="" jms_domains=""
			if ! is_valid_port "$docker_port" || [ "$((10#$docker_port))" -eq 80 ] || [ "$((10#$docker_port))" -eq 443 ]; then
				echo "错误: JumpServer 端口必须在 1-65535 之间，且不能使用 80 或 443"
				return 1
			fi
			docker_port=$((10#$docker_port))
			if [ -e "$jms_config" ]; then
				echo "检测到已有 JumpServer 配置，请使用更新功能，避免覆盖原有数据与密钥。"
				return 1
			fi
			install curl tar coreutils gettext iptables python3 || return 1
			jms_tmp=$(mktemp -d) || return 1
			if ! curl -fSL --retry 3 -o "$jms_tmp/$jms_archive" "$jms_url/$jms_archive" ||
				! (cd "$jms_tmp" && printf '%s  %s\n' "$jms_sha256" "$jms_archive" | sha256sum -c -); then
				rm -rf -- "$jms_tmp"
				echo "JumpServer 安装包下载或 SHA256 校验失败"
				return 1
			fi
			if ! tar --no-same-owner -xzf "$jms_tmp/$jms_archive" -C /opt; then
				rm -rf -- "$jms_tmp"
				return 1
			fi
			rm -rf -- "$jms_tmp"
			ip_address
			jms_domains="localhost:${docker_port},127.0.0.1:${docker_port}"
			[ -z "${ipv4_address:-}" ] || jms_domains+=",${ipv4_address}:${docker_port}"
			[ -z "${ipv6_address:-}" ] || jms_domains+=",[${ipv6_address}]:${docker_port}"
			mkdir -p /opt/jumpserver/config || return 1
			cp "$jms_dir/config-example.txt" "$jms_config" || return 1
			chmod 600 "$jms_config" || return 1
			# 官方安装器读取配置文件；仅设置环境变量 HTTP_PORT 不会生效。
			sed -i -e '/^HTTP_PORT=/d' -e '/^HTTPS_PORT=/d' -e '/^DOMAINS=/d' "$jms_config" || return 1
			printf 'HTTP_PORT=%s\nHTTPS_PORT=\nDOMAINS=%s\n' "$docker_port" "$jms_domains" >> "$jms_config" || return 1
			(cd "$jms_dir" && AUTO_INSTALL=1 ./jmsctl.sh install && ./jmsctl.sh start) || return 1
			clear
			echo "已经安装完成"
			check_docker_app_ip
			echo "初始用户名: admin"
			echo "初始密码: ChangeMe"
		}
		docker_app_update() {
			jmsctl upgrade || return 1
			echo "应用已更新"
		}
		docker_app_uninstall() {
			jmsctl uninstall || return 1
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	61)
		builtin_docker_setup 61
		local docker_name="libretranslate"
		local docker_img="libretranslate/libretranslate:latest"
		local docker_port=8061
		docker_rum() {
			docker run -d \
				-p ${docker_port}:5000 \
				--name libretranslate \
				libretranslate/libretranslate \
				--load-only ko,zt,zh,en,ja,pt,es,fr,de,ru
		}
		local docker_describe="免费开源机器翻译 API，完全自托管，它的翻译引擎由开源Argos Translate库提供支持。"
		local docker_url="官网介绍: ${gh_https_url}github.com/LibreTranslate/LibreTranslate"
		local app_size="5"
		docker_app
		  ;;
	62)
		local app_id="62"
		local app_name="RAGFlow知识库"
		local app_text="基于深度文档理解的开源 RAG（检索增强生成）引擎"
		local app_url="官方网站: ${gh_https_url}github.com/infiniflow/ragflow"
		local docker_name="ragflow-server"
		local docker_port="8062"
		local app_size="8"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/infiniflow/ragflow.git && cd ragflow/docker
			sed -i "s/- 80:80/- ${docker_port}:80/; /- 443:443/d" docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/ragflow/docker/ && docker compose down --rmi all
			cd  /home/docker/ragflow/
			git pull ${gh_proxy}github.com/infiniflow/ragflow.git main > /dev/null 2>&1
			cd  /home/docker/ragflow/docker/
			sed -i "s/- 80:80/- ${docker_port}:80/; /- 443:443/d" docker-compose.yml
			docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/ragflow/docker/ && docker compose down --rmi all
			rm -rf /home/docker/ragflow
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	63)
		local docker_name="open-webui"
		local docker_img="ghcr.io/open-webui/open-webui:main"
		local docker_port=8063
		builtin_docker_setup 63 -p HOST_PORT:8080 -v /home/docker/open-webui:/app/backend/data --name "$docker_name" --restart=always
		local docker_describe="OpenWebUI一款大语言模型网页框架，官方精简版本，支持各大模型API接入"
		local docker_url="官网介绍: ${gh_https_url}github.com/open-webui/open-webui"
		local app_size="3"
		docker_app
		  ;;
	64)
		local docker_name="it-tools"
		local docker_img="corentinth/it-tools:latest"
		local docker_port=8064
		builtin_docker_setup 64 --name "$docker_name" --restart=always -p HOST_PORT:80
		local docker_describe="对开发人员和 IT 工作者来说非常有用的工具"
		local docker_url="官网介绍: ${gh_https_url}github.com/CorentinTh/it-tools"
		docker_app
		  ;;
	65)
		builtin_docker_setup 65
		local docker_name="n8n"
		local docker_img="docker.n8n.io/n8nio/n8n"
		local docker_port=8065
		docker_rum() {
			add_yuming
			mkdir -p /home/docker/n8n
			chmod -R 777 /home/docker/n8n
			docker run -d --name n8n \
			  --restart=always \
			  -p ${docker_port}:5678 \
			  -v /home/docker/n8n:/home/node/.n8n \
			  -e N8N_HOST=${yuming} \
			  -e N8N_PORT=5678 \
			  -e N8N_PROTOCOL=https \
			  -e WEBHOOK_URL=https://${yuming}/ \
			  docker.n8n.io/n8nio/n8n
			ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
			block_container_port "$docker_name" "$ipv4_address" || return 1
		}
		local docker_describe="是一款功能强大的自动化工作流平台"
		local docker_url="官网介绍: ${gh_https_url}github.com/n8n-io/n8n"
		docker_app
		  ;;
	66)
		yt_menu_pro
		  ;;
	67)
		local docker_name="ddns-go"
		local docker_img="jeessy/ddns-go"
		local docker_port=8067
		builtin_docker_setup 67 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:9876 \
			-v /home/docker/ddns-go:/root
		local docker_describe="自动将你的公网 IP（IPv4/IPv6）实时更新到各大 DNS 服务商，实现动态域名解析。"
		local docker_url="官网介绍: ${gh_https_url}github.com/jeessy2/ddns-go"
		docker_app
		  ;;
	68)
		local docker_name="allinssl"
		local docker_img="allinssl/allinssl:latest"
		local docker_port=8068
		builtin_docker_setup 68 --name "$docker_name" -p HOST_PORT:8888 -v /home/docker/allinssl/data:/www/allinssl/data -e ALLINSSL_USER=allinssl -e ALLINSSL_PWD=allinssldocker -e ALLINSSL_URL=allinssl
		local docker_describe="开源免费的 SSL 证书自动化管理平台"
		local docker_url="官网介绍: https://allinssl.com"
		local docker_use="echo \"安全入口: /allinssl\""
		local docker_passwd="echo \"用户名: allinssl  密码: allinssldocker\""
		docker_app
		  ;;
	69)
		builtin_docker_setup 69
		local docker_name="sftpgo"
		local docker_img="drakkan/sftpgo:latest"
		local docker_port=8069
		docker_rum() {
			mkdir -p /home/docker/sftpgo/data
			mkdir -p /home/docker/sftpgo/config
			chown -R 1000:1000 /home/docker/sftpgo
			docker run -d \
			  --name sftpgo \
			  --restart=always \
			  -p ${docker_port}:8080 \
			  -p 22022:2022 \
			  --mount type=bind,source=/home/docker/sftpgo/data,target=/srv/sftpgo \
			  --mount type=bind,source=/home/docker/sftpgo/config,target=/var/lib/sftpgo \
			  drakkan/sftpgo:latest
		}
		local docker_describe="开源免费随时随地SFTP FTP WebDAV 文件传输工具"
		local docker_url="官网介绍: https://sftpgo.com/"
		docker_app
		  ;;
	70)
		builtin_docker_setup 70
		local docker_name="astrbot"
		local docker_img="soulter/astrbot:latest"
		local docker_port=8070
		docker_rum() {
			mkdir -p /home/docker/astrbot/data
			docker run -d \
			  -p ${docker_port}:6185 \
			  -p 6195:6195 \
			  -p 6196:6196 \
			  -p 6199:6199 \
			  -p 11451:11451 \
			  -v /home/docker/astrbot/data:/AstrBot/data \
			  --restart=always \
			  --name astrbot \
			  soulter/astrbot:latest
		}
		local docker_describe="开源AI聊天机器人框架，支持微信，QQ，TG接入AI大模型"
		local docker_url="官网介绍: https://astrbot.app/"
		local docker_use="echo \"用户名: astrbot  密码: astrbot\""
		docker_app
		  ;;
	71)
		builtin_docker_setup 71
		local docker_name="navidrome"
		local docker_img="deluan/navidrome:latest"
		local docker_port=8071
		docker_rum() {
			docker run -d \
			  --name navidrome \
			  --restart=always \
			  --user $(id -u):$(id -g) \
			  -v /home/docker/navidrome/music:/music \
			  -v /home/docker/navidrome/data:/data \
			  -p ${docker_port}:4533 \
			  -e ND_LOGLEVEL=info \
			  deluan/navidrome:latest
		}
		local docker_describe="是一个轻量、高性能的音乐流媒体服务器"
		local docker_url="官网介绍: https://www.navidrome.org/"
		docker_app
		  ;;
	72)
		local docker_name="bitwarden"
		local docker_img="vaultwarden/server"
		local docker_port=8072
		builtin_docker_setup 72 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:80 \
			-v /home/docker/bitwarden/data:/data
		local docker_describe="一个你可以控制数据的密码管理器"
		local docker_url="官网介绍: https://bitwarden.com/"
		docker_app
		  ;;
	73)
		builtin_docker_setup 73
		local docker_name="libretv"
		local docker_img="bestzwei/libretv:latest"
		local docker_port=8073
		docker_rum() {
			read -e -p "设置LibreTV的登录密码: " app_passwd
			docker run -d \
			  --name libretv \
			  --restart=always \
			  -p ${docker_port}:8080 \
			  -e PASSWORD=${app_passwd} \
			  bestzwei/libretv:latest
		}
		local docker_describe="免费在线视频搜索与观看平台"
		local docker_url="官网介绍: ${gh_https_url}github.com/LibreSpark/LibreTV"
		docker_app
		  ;;
	74)
		local app_id="74"
		local app_name="moontv私有影视"
		local app_text="免费在线视频搜索与观看平台"
		local app_url="视频介绍: ${gh_https_url}github.com/MoonTechLab/LunaTV"
		local docker_name="moontv-core"
		local docker_port="8074"
		local app_size="2"
		docker_app_install() {
			read -e -p "设置登录用户名: " admin
			read -e -p "设置登录用户密码: " admin_password
			read -e -p "输入授权码: " shouquanma
			mkdir -p /home/docker/moontv
			mkdir -p /home/docker/moontv/config
			mkdir -p /home/docker/moontv/data
			cd /home/docker/moontv
			curl -o /home/docker/moontv/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/moontv-docker-compose.yml
			sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/moontv/docker-compose.yml
			sed -i "s|admin_password|${admin_password}|g" /home/docker/moontv/docker-compose.yml
			sed -i "s|admin|${admin}|g" /home/docker/moontv/docker-compose.yml
			sed -i "s|shouquanma|${shouquanma}|g" /home/docker/moontv/docker-compose.yml
			cd /home/docker/moontv/
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/moontv/ && docker compose down --rmi all
			cd /home/docker/moontv/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd /home/docker/moontv/ && docker compose down --rmi all
			rm -rf /home/docker/moontv
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	75)
		local docker_name="melody"
		local docker_img="foamzou/melody:latest"
		local docker_port=8075
		builtin_docker_setup 75 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:5566 \
			-v /home/docker/melody/.profile:/app/backend/.profile
		local docker_describe="你的音乐精灵，旨在帮助你更好地管理音乐。"
		local docker_url="官网介绍: ${gh_https_url}github.com/foamzou/melody"
		docker_app
		  ;;
	76)
		local docker_name="dosgame"
		local docker_img="oldiy/dosgame-web-docker:latest"
		local docker_port=8076
		builtin_docker_setup 76 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:262
		local docker_describe="是一个中文DOS游戏合集网站"
		local docker_url="官网介绍: ${gh_https_url}github.com/rwv/chinese-dos-games"
		local app_size="2"
		docker_app
		  ;;
	77)
		builtin_docker_setup 77
		local docker_name="xunlei"
		local docker_img="cnk3x/xunlei"
		local docker_port=8077
		docker_rum() {
			read -e -p "设置登录用户名: " app_use
			read -e -p "设置登录密码: " app_passwd
			docker run -d \
			  --name xunlei \
			  --restart=always \
			  --privileged \
			  -e XL_DASHBOARD_USERNAME=${app_use} \
			  -e XL_DASHBOARD_PASSWORD=${app_passwd} \
			  -v /home/docker/xunlei/data:/xunlei/data \
			  -v /home/docker/xunlei/downloads:/xunlei/downloads \
			  -p ${docker_port}:2345 \
			  cnk3x/xunlei
		}
		local docker_describe="迅雷你的离线高速BT磁力下载工具"
		local docker_url="官网介绍: ${gh_https_url}github.com/cnk3x/xunlei"
		local docker_use="echo \"手机登录迅雷，再输入邀请码，邀请码: 迅雷牛通\""
		docker_app
		  ;;
	78)
		local app_id="78"
		local app_name="PandaWiki"
		local app_text="PandaWiki是一款AI大模型驱动的开源智能文档管理系统，强烈建议不要自定义端口部署。"
		local app_url="官方介绍: ${gh_https_url}github.com/chaitin/PandaWiki"
		local docker_name="panda-wiki-nginx"
		local docker_port="2443"
		local app_size="2"
		docker_app_install() {
			bash -c "$(curl -fsSLk https://release.baizhi.cloud/panda-wiki/manager.sh)"
		}
		docker_app_update() {
			docker_app_install
		}
		docker_app_uninstall() {
			docker_app_install
		}
		docker_app_plus
		  ;;
	79)
		builtin_docker_setup 79
		local docker_name="beszel"
		local docker_img="henrygd/beszel"
		local docker_port=8079
		docker_rum() {
			mkdir -p /home/docker/beszel && \
			docker run -d \
			  --name beszel \
			  --restart=always \
			  -v /home/docker/beszel:/beszel_data \
			  -p ${docker_port}:8090 \
			  henrygd/beszel
		}
		local docker_describe="Beszel轻量易用的服务器监控"
		local docker_url="官网介绍: https://beszel.dev/zh/"
		docker_app
		  ;;
	80)
		  local app_id="80"
		  local app_name="linkwarden书签管理"
		  local app_text="一个开源的自托管书签管理平台，支持标签、搜索和团队协作。"
		  local app_url="官方网站: https://linkwarden.app/"
		  local docker_name="linkwarden-linkwarden-1"
		  local docker_port="8080"
		  local app_size="3"
		  docker_app_install() {
			  install git openssl
			  mkdir -p /home/docker/linkwarden && cd /home/docker/linkwarden
			  # 下载官方 docker-compose 和 env 文件
			  curl -O ${gh_proxy}raw.githubusercontent.com/linkwarden/linkwarden/refs/heads/main/docker-compose.yml
			  curl -L ${gh_proxy}raw.githubusercontent.com/linkwarden/linkwarden/refs/heads/main/.env.sample -o ".env"
			  # 生成随机密钥与密码
			  local ADMIN_EMAIL="admin@example.com"
			  local ADMIN_PASSWORD=$(openssl rand -hex 8)
			  sed -i "s|^NEXTAUTH_URL=.*|NEXTAUTH_URL=http://localhost:${docker_port}/api/v1/auth|g" .env
			  sed -i "s|^NEXTAUTH_SECRET=.*|NEXTAUTH_SECRET=$(openssl rand -hex 32)|g" .env
			  sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 16)|g" .env
			  sed -i "s|^MEILI_MASTER_KEY=.*|MEILI_MASTER_KEY=$(openssl rand -hex 32)|g" .env
			  # 追加管理员账号信息
			  echo "ADMIN_EMAIL=${ADMIN_EMAIL}" >> .env
			  echo "ADMIN_PASSWORD=${ADMIN_PASSWORD}" >> .env
			  sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/linkwarden/docker-compose.yml
			  # 启动容器
			  docker compose up -d
			  clear
			  echo "已经安装完成"
		  	  check_docker_app_ip
		  }
		  docker_app_update() {
			  cd /home/docker/linkwarden && docker compose down --rmi all
			  curl -O ${gh_proxy}raw.githubusercontent.com/linkwarden/linkwarden/refs/heads/main/docker-compose.yml
			  curl -L ${gh_proxy}raw.githubusercontent.com/linkwarden/linkwarden/refs/heads/main/.env.sample -o ".env.new"
			  # 保留原本的变量
			  source .env
			  mv .env.new .env
			  echo "NEXTAUTH_URL=$NEXTAUTH_URL" >> .env
			  echo "NEXTAUTH_SECRET=$NEXTAUTH_SECRET" >> .env
			  echo "POSTGRES_PASSWORD=$POSTGRES_PASSWORD" >> .env
			  echo "MEILI_MASTER_KEY=$MEILI_MASTER_KEY" >> .env
			  echo "ADMIN_EMAIL=$ADMIN_EMAIL" >> .env
			  echo "ADMIN_PASSWORD=$ADMIN_PASSWORD" >> .env
			  sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/linkwarden/docker-compose.yml
			  docker compose up -d
		  }
		  docker_app_uninstall() {
			  cd /home/docker/linkwarden && docker compose down --rmi all
			  rm -rf /home/docker/linkwarden
			  echo "应用已卸载"
		  }
		  docker_app_plus
		  ;;
	81)
		  local app_id="81"
		  local app_name="JitsiMeet视频会议"
		  local app_text="一个开源的安全视频会议解决方案，支持多人在线会议、屏幕共享与加密通信。"
		  local app_url="官方网站: https://jitsi.org/"
		  local docker_name="jitsi"
		  local docker_app_service="jitsi-web-1"
		  local docker_port="8081"
		  local app_size="3"
		  docker_app_install() {
			  add_yuming
			  mkdir -p /home/docker/jitsi && cd /home/docker/jitsi
			  rm -rf docker-jitsi-meet-* jitsi.zip
			  local jitsi_zip_url=$(wget -q -O - https://api.github.com/repos/jitsi/docker-jitsi-meet/releases/latest | grep -m1 '"zipball_url"' | cut -d\" -f4)
			  if [ -z "$jitsi_zip_url" ]; then
				  echo "Failed to get Jitsi Meet latest download URL"
				  return 1
			  fi
			  wget -O jitsi.zip "$jitsi_zip_url"
			  unzip -q jitsi.zip
			  cd "$(find . -maxdepth 1 -type d -name '*docker-jitsi-meet*' | head -n 1)"
			  cp env.example .env
			  ./gen-passwords.sh
			  mkdir -p /home/docker/jitsi/config/{web,transcripts,prosody/config,prosody/prosody-plugins-custom,jicofo,jvb,jigasi,jibri}
			  sed -i "s|^CONFIG=.*|CONFIG=/home/docker/jitsi/config|" .env
			  grep -q '^COMPOSE_PROJECT_NAME=' .env && sed -i "s|^COMPOSE_PROJECT_NAME=.*|COMPOSE_PROJECT_NAME=jitsi|" .env || echo "COMPOSE_PROJECT_NAME=jitsi" >> .env
			  sed -i "s|^HTTP_PORT=.*|HTTP_PORT=${docker_port}|" .env
			  sed -i "s|^#\?PUBLIC_URL=.*|PUBLIC_URL=https://$yuming|" .env
			  grep -q '^PUBLIC_URL=' .env || echo "PUBLIC_URL=https://$yuming" >> .env
			  grep -q '^DISABLE_HTTPS=' .env && sed -i "s|^DISABLE_HTTPS=.*|DISABLE_HTTPS=1|" .env || echo "DISABLE_HTTPS=1" >> .env
			  grep -q '^ENABLE_HTTP_REDIRECT=' .env && sed -i "s|^ENABLE_HTTP_REDIRECT=.*|ENABLE_HTTP_REDIRECT=0|" .env || echo "ENABLE_HTTP_REDIRECT=0" >> .env
			  sed -i "/'\${HTTPS_PORT}:443'/d" docker-compose.yml
			  docker compose up -d
			  local jitsi_web_container=$(docker compose ps -q web)
			  ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
			  [ -n "$jitsi_web_container" ] && block_container_port "$jitsi_web_container" "$ipv4_address"
		  }
		  docker_app_update() {
			  cd /home/docker/jitsi
			  cd "$(find . -maxdepth 1 -type d -name '*docker-jitsi-meet*' | head -n 1)"
			  docker compose pull
			  docker compose up -d
		  }
		  docker_app_uninstall() {
			  cd /home/docker/jitsi
			  cd "$(find . -maxdepth 1 -type d -name '*docker-jitsi-meet*' | head -n 1)"
			  docker compose down --rmi all
			  rm -rf /home/docker/jitsi
			  echo "应用已卸载"
		  }
		  docker_app_plus
		  ;;
	82)
		builtin_docker_setup 82
		local docker_name="gpt-load"
		local docker_img="tbphp/gpt-load:latest"
		local docker_port=8082
		docker_rum() {
			read -e -p "设置${docker_name}的登录密钥（sk-开头字母和数字组合）如: sk-159kejilionyyds163: " app_passwd
			mkdir -p /home/docker/gpt-load && \
			docker run -d --name gpt-load \
				-p ${docker_port}:3001 \
				-e AUTH_KEY=${app_passwd} \
				-v "/home/docker/gpt-load/data":/app/data \
				tbphp/gpt-load:latest
		}
		local docker_describe="高性能AI接口透明代理服务"
		local docker_url="官网介绍: https://www.gpt-load.com/"
		docker_app
		  ;;
	83)
		builtin_docker_setup 83
		local docker_name="komari"
		local docker_img="ghcr.io/komari-monitor/komari:latest"
		local docker_port=8083
		docker_rum() {
			mkdir -p /home/docker/komari && \
			docker run -d \
			  --name komari \
			  -p ${docker_port}:25774 \
			  -v /home/docker/komari:/app/data \
			  -e TZ=Asia/Shanghai \
			  --restart=always \
			  ghcr.io/komari-monitor/komari:latest
		}
		local docker_describe="轻量级的自托管服务器监控工具"
		local docker_url="官网介绍: ${gh_https_url}github.com/komari-monitor/komari/tree/main"
		docker_app
		  ;;
	84)
		builtin_docker_setup 84
		local docker_name="wallos"
		local docker_img="bellamy/wallos:latest"
		local docker_port=8084
		docker_rum() {
			mkdir -p /home/docker/wallos && \
			docker run -d --name wallos \
			  -v /home/docker/wallos/db:/var/www/html/db \
			  -v /home/docker/wallos/logos:/var/www/html/images/uploads/logos \
			  -e TZ=UTC \
			  -p ${docker_port}:80 \
			  --restart=always \
			  bellamy/wallos:latest
		}
		local docker_describe="开源个人订阅追踪器，可用于财务管理"
		local docker_url="官网介绍: ${gh_https_url}github.com/ellite/Wallos"
		docker_app
		  ;;
	85)
		  local app_id="85"
		  local app_name="immich图片视频管理器"
		  local app_text="高性能自托管照片和视频管理解决方案。"
		  local app_url="官网介绍: ${gh_https_url}github.com/immich-app/immich"
		  local docker_name="immich_server"
		  local docker_port="8085"
		  local app_size="3"
		  docker_app_install() {
			  install git openssl wget
			  mkdir -p /home/docker/${docker_name} && cd /home/docker/${docker_name}
			  wget -O docker-compose.yml ${gh_proxy}github.com/immich-app/immich/releases/latest/download/docker-compose.yml
			  wget -O .env ${gh_proxy}github.com/immich-app/immich/releases/latest/download/example.env
			  sed -i "s/2283:2283/${docker_port}:2283/g" /home/docker/${docker_name}/docker-compose.yml
			  docker compose up -d
			  clear
			  echo "已经安装完成"
		  	  check_docker_app_ip
		  }
		  docker_app_update() {
				cd /home/docker/${docker_name} && docker compose down --rmi all
				docker_app_install
		  }
		  docker_app_uninstall() {
			  cd /home/docker/${docker_name} && docker compose down --rmi all
			  rm -rf /home/docker/${docker_name}
			  echo "应用已卸载"
		  }
		  docker_app_plus
		  ;;
	86)
		builtin_docker_setup 86
		local docker_name="jellyfin"
		local docker_img="jellyfin/jellyfin"
		local docker_port=8086
		docker_rum() {
			mkdir -p /home/docker/jellyfin/media
			chmod -R 777 /home/docker/jellyfin
			docker run -d \
			  --name jellyfin \
			  --user root \
			  --volume /home/docker/jellyfin/config:/config \
			  --volume /home/docker/jellyfin/cache:/cache \
			  --mount type=bind,source=/home/docker/jellyfin/media,target=/media \
			  -p ${docker_port}:8096 \
			  -p 7359:7359/udp \
			  --restart=always \
			  jellyfin/jellyfin
		}
		local docker_describe="是一款开源媒体服务器软件"
		local docker_url="官网介绍: https://jellyfin.org/"
		docker_app
		  ;;
	87)
		local docker_name="synctv"
		local docker_img="synctvorg/synctv"
		local docker_port=8087
		builtin_docker_setup 87 --name "$docker_name" \
			-v /home/docker/synctv:/root/.synctv \
			-p HOST_PORT:8080 \
			--restart=always
		local docker_describe="远程一起观看电影和直播的程序。它提供了同步观影、直播、聊天等功能"
		local docker_url="官网介绍: ${gh_https_url}github.com/synctv-org/synctv"
		local docker_use="echo \"初始账号和密码: root  登陆后请及时修改登录密码\""
		docker_app
		  ;;
	88)
		local docker_name="owncast"
		local docker_img="owncast/owncast:latest"
		local docker_port=8088
		builtin_docker_setup 88 --name "$docker_name" \
			-p HOST_PORT:8080 \
			-p 1935:1935 \
			-v /home/docker/owncast/data:/app/data \
			--restart=always
		local docker_describe="开源、免费的自建直播平台"
		local docker_url="官网介绍: https://owncast.online"
		local docker_use="echo \"访问地址后面带 /admin 访问管理员页面\""
		local docker_passwd="echo \"初始账号: admin  初始密码: abc123  登陆后请及时修改登录密码\""
		docker_app
		  ;;
	89)
		local docker_name="file-code-box"
		local docker_img="lanol/filecodebox:latest"
		local docker_port=8089
		builtin_docker_setup 89 --name "$docker_name" \
			-p HOST_PORT:12345 \
			-v /home/docker/file-code-box/data:/app/data \
			--restart=always
		local docker_describe="匿名口令分享文本和文件，像拿快递一样取文件"
		local docker_url="官网介绍: ${gh_https_url}github.com/vastsa/FileCodeBox"
		local docker_use="echo \"访问地址后面带 /#/admin 访问管理员页面\""
		local docker_passwd="echo \"管理员密码: FileCodeBox2023\""
		docker_app
		  ;;
	90)
		builtin_docker_setup 90
		local docker_name="matrix"
		local docker_img="matrixdotorg/synapse:latest"
		local docker_port=8090
		docker_rum() {
			add_yuming
			if [ ! -d /home/docker/matrix/data ]; then
				docker run --rm \
				  -v /home/docker/matrix/data:/data \
				  -e SYNAPSE_SERVER_NAME=${yuming} \
				  -e SYNAPSE_REPORT_STATS=yes \
				  --name matrix \
				  matrixdotorg/synapse:latest generate
			fi
			docker run -d \
			  --name matrix \
			  -v /home/docker/matrix/data:/data \
			  -p ${docker_port}:8008 \
			  --restart=always \
			  matrixdotorg/synapse:latest
			echo "创建初始用户或管理员。请设置以下内容用户名和密码以及是否为管理员。"
			docker exec -it matrix register_new_matrix_user \
			  http://localhost:8008 \
			  -c /data/homeserver.yaml
			sed -i '/^enable_registration:/d' /home/docker/matrix/data/homeserver.yaml
			sed -i '/^# vim:ft=yaml/i enable_registration: true' /home/docker/matrix/data/homeserver.yaml
			sed -i '/^enable_registration_without_verification:/d' /home/docker/matrix/data/homeserver.yaml
			sed -i '/^# vim:ft=yaml/i enable_registration_without_verification: true' /home/docker/matrix/data/homeserver.yaml
			docker restart matrix
			ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
			block_container_port "$docker_name" "$ipv4_address" || return 1
		}
		local docker_describe="Matrix是一个去中心化的聊天协议"
		local docker_url="官网介绍: https://matrix.org/"
		docker_app
		  ;;
	91)
		local app_id="91"
		local app_name="gitea私有代码仓库"
		local app_text="免费新一代的代码托管平台，提供接近 GitHub 的使用体验。"
		local app_url="视频介绍: ${gh_https_url}github.com/go-gitea/gitea"
		local docker_name="gitea"
		local docker_port="8091"
		local app_size="2"
		docker_app_install() {
			mkdir -p /home/docker/gitea
			mkdir -p /home/docker/gitea/gitea
			mkdir -p /home/docker/gitea/data
			mkdir -p /home/docker/gitea/postgres
			cd /home/docker/gitea
			curl -o /home/docker/gitea/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/gitea-docker-compose.yml
			sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/gitea/docker-compose.yml
			cd /home/docker/gitea/
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/gitea/ && docker compose down --rmi all
			cd /home/docker/gitea/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd /home/docker/gitea/ && docker compose down --rmi all
			rm -rf /home/docker/gitea
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	92)
		local docker_name="filebrowser"
		local docker_img="hurlenko/filebrowser"
		local docker_port=8092
		builtin_docker_setup 92 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:8080 \
			-v /home/docker/filebrowser/data:/data \
			-v /home/docker/filebrowser/config:/config \
			-e FB_BASEURL=/filebrowser
		local docker_describe="是一个基于Web的文件管理器"
		local docker_url="官网介绍: https://filebrowser.org/"
		local docker_use="docker logs filebrowser"
		docker_app
		  ;;
	93)
		builtin_docker_setup 93
		local docker_name="dufs"
		local docker_img="sigoden/dufs"
		local docker_port=8093
		docker_rum() {
			docker run -d \
			  --name ${docker_name} \
			  --restart=always \
			  -v /home/docker/${docker_name}:/data \
			  -p ${docker_port}:5000 \
			  ${docker_img} /data -A
		}
		local docker_describe="极简静态文件服务器，支持上传下载"
		local docker_url="官网介绍: ${gh_https_url}github.com/sigoden/dufs"
		docker_app
		;;
	94)
		builtin_docker_setup 94
		local docker_name="gopeed"
		local docker_img="liwei2633/gopeed"
		local docker_port=8094
		docker_rum() {
			read -e -p "设置登录用户名: " app_use
			read -e -p "设置登录密码: " app_passwd
			docker run -d \
			  --name ${docker_name} \
			  --restart=always \
			  -v /home/docker/${docker_name}/downloads:/app/Downloads \
			  -v /home/docker/${docker_name}/storage:/app/storage \
			  -p ${docker_port}:9999 \
			  ${docker_img} -u ${app_use} -p ${app_passwd}
		}
		local docker_describe="分布式高速下载工具，支持多种协议"
		local docker_url="官网介绍: ${gh_https_url}github.com/GopeedLab/gopeed"
		docker_app
		;;
	95)
		local app_id="95"
		local app_name="paperless文档管理平台"
		local app_text="开源的电子文档管理系统，它的主要用途是把你的纸质文件数字化并管理起来。"
		local app_url="视频介绍: https://docs.paperless-ngx.com/"
		local docker_name="paperless-webserver-1"
		local docker_port="8095"
		local app_size="2"
		docker_app_install() {
			mkdir -p /home/docker/paperless
			mkdir -p /home/docker/paperless/export
			mkdir -p /home/docker/paperless/consume
			cd /home/docker/paperless
			curl -o /home/docker/paperless/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/paperless-ngx/paperless-ngx/refs/heads/main/docker/compose/docker-compose.postgres-tika.yml
			curl -o /home/docker/paperless/docker-compose.env ${gh_proxy}raw.githubusercontent.com/paperless-ngx/paperless-ngx/refs/heads/main/docker/compose/.env
			sed -i "s/8000:8000/${docker_port}:8000/g" /home/docker/paperless/docker-compose.yml
			cd /home/docker/paperless
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/paperless/ && docker compose down --rmi all
			docker_app_install
		}
		docker_app_uninstall() {
			cd /home/docker/paperless/ && docker compose down --rmi all
			rm -rf /home/docker/paperless
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	96)
		local app_id="96"
		local app_name="2FAuth自托管二步验证器"
		local app_text="自托管的双重身份验证 (2FA) 账户管理和验证码生成工具。"
		local app_url="官网: ${gh_https_url}github.com/Bubka/2FAuth"
		local docker_name="2fauth"
		local docker_port="8096"
		local app_size="1"
		docker_app_install() {
			add_yuming
			mkdir -p /home/docker/2fauth
			mkdir -p /home/docker/2fauth/data
			chmod -R 777 /home/docker/2fauth/
			cd /home/docker/2fauth
			curl -o /home/docker/2fauth/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/2fauth-docker-compose.yml
			sed -i "s/8000:8000/${docker_port}:8000/g" /home/docker/2fauth/docker-compose.yml
			sed -i "s/yuming.com/${yuming}/g" /home/docker/2fauth/docker-compose.yml
			cd /home/docker/2fauth
			docker compose up -d
			ldnmp_Proxy ${yuming} 127.0.0.1 ${docker_port}
			block_container_port "$docker_name" "$ipv4_address" || return 1
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/2fauth/ && docker compose down --rmi all
			docker_app_install
		}
		docker_app_uninstall() {
			cd /home/docker/2fauth/ && docker compose down --rmi all
			rm -rf /home/docker/2fauth
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	97)
		builtin_docker_setup 97
		local docker_name="wireguard"
		local docker_img="lscr.io/linuxserver/wireguard:latest"
		local docker_port=8097
		docker_rum() {
		read -e -p  "请输入组网的客户端数量 (默认 5): " COUNT
		COUNT=${COUNT:-5}
		read -e -p  "请输入 WireGuard 网段 (默认 10.13.13.0): " NETWORK
		NETWORK=${NETWORK:-10.13.13.0}
		PEERS=$(seq -f "wg%02g" 1 "$COUNT" | paste -sd,)
		ip link delete wg0 &>/dev/null
		ip_address
		docker run -d \
		  --name=wireguard \
		  --network host \
		  --cap-add=NET_ADMIN \
		  --cap-add=SYS_MODULE \
		  -e PUID=1000 \
		  -e PGID=1000 \
		  -e TZ=Etc/UTC \
		  -e SERVERURL=${ipv4_address} \
		  -e SERVERPORT=51820 \
		  -e PEERS=${PEERS} \
		  -e INTERNAL_SUBNET=${NETWORK} \
		  -e ALLOWEDIPS=${NETWORK}/24 \
		  -e PERSISTENTKEEPALIVE_PEERS=all \
		  -e LOG_CONFS=true \
		  -v /home/docker/wireguard/config:/config \
		  -v /lib/modules:/lib/modules \
		  --restart=always \
		  lscr.io/linuxserver/wireguard:latest
		sleep 3
		docker exec wireguard sh -c "
		f='/config/wg_confs/wg0.conf'
		sed -i 's/51820/${docker_port}/g' \$f
		"
		docker exec wireguard sh -c "
		for d in /config/peer_*; do
		  sed -i 's/51820/${docker_port}/g' \$d/*.conf
		done
		"
		docker exec wireguard sh -c '
		for d in /config/peer_*; do
		  sed -i "/^DNS/d" "$d"/*.conf
		done
		'
		docker exec wireguard sh -c '
		for d in /config/peer_*; do
		  for f in "$d"/*.conf; do
			grep -q "^PersistentKeepalive" "$f" || \
			sed -i "/^AllowedIPs/ a PersistentKeepalive = 25" "$f"
		  done
		done
		'
		docker exec wireguard bash -c '
		for d in /config/peer_*; do
		  cd "$d" || continue
		  conf_file=$(ls *.conf)
		  base_name="${conf_file%.conf}"
		  qrencode -o "$base_name.png" < "$conf_file"
		done
		'
		docker restart wireguard
		sleep 2
		echo
		echo -e "${gl_huang}所有客户端二维码配置: ${gl_bai}"
		docker exec wireguard bash -c 'for i in $(ls /config | grep peer_ | sed "s/peer_//"); do echo "--- $i ---"; /app/show-peer $i; done'
		sleep 2
		echo
		echo -e "${gl_huang}所有客户端配置代码: ${gl_bai}"
		docker exec wireguard sh -c 'for d in /config/peer_*; do echo "# $(basename $d) "; cat $d/*.conf; echo; done'
		sleep 2
		echo -e "${gl_lv}${COUNT}个客户端配置全部输出，使用方法如下：${gl_bai}"
		echo -e "${gl_lv}1. 手机下载wg的APP，扫描上方二维码，可以快速连接网络${gl_bai}"
		echo -e "${gl_lv}2. Windows下载客户端，复制配置代码连接网络。${gl_bai}"
		echo -e "${gl_lv}3. Linux用脚本部署WG客户端，复制配置代码连接网络。${gl_bai}"
		echo -e "${gl_lv}官方客户端下载方式: https://www.wireguard.com/install/${gl_bai}"
		break_end
		}
		local docker_describe="现代化、高性能的虚拟专用网络工具"
		local docker_url="官网介绍: https://www.wireguard.com/"
		docker_app
		;;
	98)
		builtin_docker_setup 98
		local docker_name="wireguardc"
		local docker_img="kjlion/wireguard:alpine"
		local docker_port=51820
		docker_rum() {
			mkdir -p /home/docker/wireguard/config/
			local CONFIG_FILE="/home/docker/wireguard/config/wg0.conf"
			# 创建目录（如果不存在）
			mkdir -p "$(dirname "$CONFIG_FILE")"
			echo "请粘贴你的客户端配置，连续按两次回车保存："
			# 初始化变量
			input=""
			empty_line_count=0
			# 逐行读取用户输入
			while IFS= read -r line; do
				if [[ -z "$line" ]]; then
					((empty_line_count++))
					if [[ $empty_line_count -ge 2 ]]; then
						break
					fi
				else
					empty_line_count=0
					input+="$line"$'\n'
				fi
			done
			# 写入配置文件
			echo "$input" > "$CONFIG_FILE"
			echo "客户端配置已保存到 $CONFIG_FILE"
			ip link delete wg0 &>/dev/null
			docker run -d \
			  --name wireguardc \
			  --network host \
			  --cap-add NET_ADMIN \
			  --cap-add SYS_MODULE \
			  -v /home/docker/wireguard/config:/config \
			  -v /lib/modules:/lib/modules:ro \
			  --restart=always \
			  kjlion/wireguard:alpine
			sleep 3
			docker logs wireguardc
		break_end
		}
		local docker_describe="现代化、高性能的虚拟专用网络工具"
		local docker_url="官网介绍: https://www.wireguard.com/"
		docker_app
		;;
	99)
		local app_id="99"
		local app_name="dsm群晖虚拟机"
		local app_text="Docker容器中的虚拟DSM"
		local app_url="官网: ${gh_https_url}github.com/vdsm/virtual-dsm"
		local docker_name="dsm"
		local docker_port="8099"
		local app_size="16"
		docker_app_install() {
			read -e -p "设置 CPU 核数 (默认 2): " CPU_CORES
			local CPU_CORES=${CPU_CORES:-2}
			read -e -p "设置内存大小 (默认 4G): " RAM_SIZE
			local RAM_SIZE=${RAM_SIZE:-4}
			mkdir -p /home/docker/dsm
			mkdir -p /home/docker/dsm/dev
			chmod -R 777 /home/docker/dsm/
			cd /home/docker/dsm
			curl -o /home/docker/dsm/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/dsm-docker-compose.yml
			sed -i "s/5000:5000/${docker_port}:5000/g" /home/docker/dsm/docker-compose.yml
			sed -i "s|CPU_CORES: "2"|CPU_CORES: "${CPU_CORES}"|g" /home/docker/dsm/docker-compose.yml
			sed -i "s|RAM_SIZE: "2G"|RAM_SIZE: "${RAM_SIZE}G"|g" /home/docker/dsm/docker-compose.yml
			cd /home/docker/dsm
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd /home/docker/dsm/ && docker compose down --rmi all
			docker_app_install
		}
		docker_app_uninstall() {
			cd /home/docker/dsm/ && docker compose down --rmi all
			rm -rf /home/docker/dsm
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	100)
		local docker_name="syncthing"
		local docker_img="syncthing/syncthing:latest"
		local docker_port=8100
		builtin_docker_setup 100 --name="$docker_name" \
			--hostname=my-syncthing \
			--restart=always \
			-p HOST_PORT:8384 \
			-p 22000:22000/tcp \
			-p 22000:22000/udp \
			-p 21027:21027/udp \
			-v /home/docker/syncthing:/var/syncthing
		local docker_describe="开源的点对点文件同步工具，类似于 Dropbox、Resilio Sync，但完全去中心化。"
		local docker_url="官网介绍: ${gh_https_url}github.com/syncthing/syncthing"
		docker_app
		;;
	101)
		local app_id="101"
		local app_name="AI视频生成工具"
		local app_text="MoneyPrinterTurbo是一款使用AI大模型合成高清短视频的工具"
		local app_url="官方网站: ${gh_https_url}github.com/harry0703/MoneyPrinterTurbo"
		local docker_name="moneyprinterturbo"
		local docker_port="8101"
		local app_size="3"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/harry0703/MoneyPrinterTurbo.git && cd MoneyPrinterTurbo/
			sed -i "s/8501:8501/${docker_port}:8501/g" /home/docker/MoneyPrinterTurbo/docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/MoneyPrinterTurbo/ && docker compose down --rmi all
			cd  /home/docker/MoneyPrinterTurbo/
			git pull ${gh_proxy}github.com/harry0703/MoneyPrinterTurbo.git main > /dev/null 2>&1
			sed -i "s/8501:8501/${docker_port}:8501/g" /home/docker/MoneyPrinterTurbo/docker-compose.yml
			cd  /home/docker/MoneyPrinterTurbo/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/MoneyPrinterTurbo/ && docker compose down --rmi all
			rm -rf /home/docker/MoneyPrinterTurbo
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	102)
		local docker_name="vocechat-server"
		local docker_img="privoce/vocechat-server:latest"
		local docker_port=8102
		builtin_docker_setup 102 --restart=always \
			-p HOST_PORT:3000 \
			--name "$docker_name" \
			-v /home/docker/vocechat/data:/home/vocechat-server/data
		local docker_describe="是一款支持独立部署的个人云社交媒体聊天服务"
		local docker_url="官网介绍: ${gh_https_url}github.com/Privoce/vocechat-web"
		docker_app
		  ;;
	103)
		local app_id="103"
		local app_name="Umami网站统计工具"
		local app_text="开源、轻量、隐私友好的网站分析工具，类似于GoogleAnalytics。"
		local app_url="官方网站: ${gh_https_url}github.com/umami-software/umami"
		local docker_name="umami-umami-1"
		local docker_port="8103"
		local app_size="1"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/umami-software/umami.git && cd umami
			sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/umami/docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
			echo "初始用户名: admin"
			echo "初始密码: umami"
		}
		docker_app_update() {
			cd  /home/docker/umami/ && docker compose down --rmi all
			cd  /home/docker/umami/
			git pull ${gh_proxy}github.com/umami-software/umami.git main > /dev/null 2>&1
			sed -i "s/8501:8501/${docker_port}:8501/g" /home/docker/umami/docker-compose.yml
			cd  /home/docker/umami/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/umami/ && docker compose down --rmi all
			rm -rf /home/docker/umami
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	104)
		stream_panel
		  ;;
	105)
		builtin_docker_setup 105
		local docker_name="siyuan"
		local docker_img="b3log/siyuan"
		local docker_port=8105
		docker_rum() {
			read -e -p "设置登录密码: " app_passwd
			docker run -d \
			  --name siyuan \
			  --restart=always \
			  -v /home/docker/siyuan/workspace:/siyuan/workspace \
			  -p ${docker_port}:6806 \
			  -e PUID=1001 \
			  -e PGID=1002 \
			  b3log/siyuan \
			  --workspace=/siyuan/workspace/ \
			  --accessAuthCode="${app_passwd}"
		}
		local docker_describe="思源笔记是一款隐私优先的知识管理系统"
		local docker_url="官网介绍: ${gh_https_url}github.com/siyuan-note/siyuan"
		docker_app
		  ;;
	106)
		local docker_name="drawnix"
		local docker_img="pubuzhixing/drawnix"
		local docker_port=8106
		builtin_docker_setup 106 --restart=always  \
			--name "$docker_name" \
			-p HOST_PORT:80
		local docker_describe="是一款强大的开源白板工具，集成思维导图、流程图等。"
		local docker_url="官网介绍: ${gh_https_url}github.com/plait-board/drawnix"
		docker_app
		  ;;
	107)
		local docker_name="pansou"
		local docker_img="ghcr.io/fish2018/pansou-web"
		local docker_port=8107
		builtin_docker_setup 107 --name "$docker_name" \
			--restart=always \
			-p HOST_PORT:80 \
			-v /home/docker/pansou/data:/app/data \
			-v /home/docker/pansou/logs:/app/logs \
			-e ENABLED_PLUGINS="hunhepan,jikepan,panwiki,pansearch,panta,qupansou,
susu,thepiratebay,wanou,xuexizhinan,panyq,zhizhen,labi,muou,ouge,shandian,
duoduo,huban,cyg,erxiao,miaoso,fox4k,pianku,clmao,wuji,cldi,xiaozhang,
libvio,leijing,xb6v,xys,ddys,hdmoli,yuhuage,u3c3,javdb,clxiong,jutoushe,
sdso,xiaoji,xdyh,haisou,bixin,djgou,nyaa,xinjuc,aikanzy,qupanshe,xdpan,
discourse,yunsou,ahhhhfs,nsgame,gying"
		local docker_describe="PanSou是一个高性能的网盘资源搜索API服务。"
		local docker_url="官网介绍: ${gh_https_url}github.com/fish2018/pansou"
		docker_app
		  ;;
	108)
		local app_id="108"
		local app_name="LangBot聊天机器人"
		local app_text="是一个开源的大语言模型原生即时通信机器人开发平台"
		local app_url="官方网站: ${gh_https_url}github.com/langbot-app/LangBot"
		local docker_name="langbot_plugin_runtime"
		local docker_port="8108"
		local app_size="1"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/langbot-app/LangBot && cd LangBot/docker
			sed -i "s/5300:5300/${docker_port}:5300/g" /home/docker/LangBot/docker/docker-compose.yaml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/LangBot/docker && docker compose down --rmi all
			cd  /home/docker/LangBot/
			git pull ${gh_proxy}github.com/langbot-app/LangBot main > /dev/null 2>&1
			sed -i "s/5300:5300/${docker_port}:5300/g" /home/docker/LangBot/docker/docker-compose.yaml
			cd  /home/docker/LangBot/docker/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/LangBot/docker/ && docker compose down --rmi all
			rm -rf /home/docker/LangBot
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	109)
		local docker_name="zfile"
		local docker_img="zhaojun1998/zfile:latest"
		local docker_port=8109
		builtin_docker_setup 109 --name="$docker_name" --restart=always \
			-p HOST_PORT:8080 \
			-v /home/docker/zfile/db:/root/.zfile-v4/db \
			-v /home/docker/zfile/logs:/root/.zfile-v4/logs \
			-v /home/docker/zfile/file:/data/file \
			-v /home/docker/zfile/application.properties:/root/.zfile-v4/application.properties
		local docker_describe="是一个适用于个人或小团队的在线网盘程序。"
		local docker_url="官网介绍: ${gh_https_url}github.com/zfile-dev/zfile"
		docker_app
		  ;;
	110)
		local app_id="110"
		local app_name="karakeep书签管理"
		local app_text="是一款可自行托管的书签应用，带有人工智能功能，专为数据囤积者而设计。"
		local app_url="官方网站: ${gh_https_url}github.com/karakeep-app/karakeep"
		local docker_name="docker-web-1"
		local docker_port="8110"
		local app_size="1"
		docker_app_install() {
			install git
			mkdir -p  /home/docker/ && cd /home/docker/ && git clone ${gh_proxy}github.com/karakeep-app/karakeep.git && cd karakeep/docker && cp .env.sample .env
			sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/karakeep/docker/docker-compose.yml
			docker compose up -d
			clear
			echo "已经安装完成"
			check_docker_app_ip
		}
		docker_app_update() {
			cd  /home/docker/karakeep/docker/ && docker compose down --rmi all
			cd  /home/docker/karakeep/
			git pull ${gh_proxy}github.com/karakeep-app/karakeep.git main > /dev/null 2>&1
			sed -i "s/3000:3000/${docker_port}:3000/g" /home/docker/karakeep/docker/docker-compose.yml
			cd  /home/docker/karakeep/docker/ && docker compose up -d
		}
		docker_app_uninstall() {
			cd  /home/docker/karakeep/docker/ && docker compose down --rmi all
			rm -rf /home/docker/karakeep
			echo "应用已卸载"
		}
		docker_app_plus
		  ;;
	111)
		local docker_name="convertx"
		local docker_img="ghcr.io/c4illin/convertx:latest"
		local docker_port=8111
		builtin_docker_setup 111 --name="$docker_name" --restart=always \
			-p HOST_PORT:3000 \
			-v /home/docker/convertx:/app/data
		local docker_describe="是一个功能强大的多格式文件转换工具（支持文档、图像、音频视频等）强烈建议添加域名访问"
		local docker_url="项目地址: ${gh_https_url}github.com/c4illin/ConvertX"
		local app_size="2"
		docker_app
		  ;;
	112)
		builtin_docker_setup 112
		local docker_name="lucky"
		local docker_img="gdy666/lucky:v2"
		# 由于 Lucky 使用 host 网络模式，这里的端口仅作记录/说明参考，实际由应用自身控制（默认16601）
		local docker_port=8112
		docker_rum() {
			docker run -d --name=${docker_name} --restart=always \
				--network host \
				-v /home/docker/lucky/conf:/app/conf \
				-v /var/run/docker.sock:/var/run/docker.sock \
				${docker_img}
			echo "正在等待 Lucky 初始化..."
			sleep 10
			docker exec lucky /app/lucky -rSetHttpAdminPort ${docker_port}
		}
		local docker_describe="Lucky 是一个大内网穿透及端口转发管理工具，支持 DDNS、反向代理、WOL 等功能。"
		local docker_url="项目地址: ${gh_https_url}github.com/gdy666/lucky"
		local docker_use="echo \"默认账号密码: 666\""
		docker_app
		  ;;
	113)
		builtin_docker_setup 113
		local docker_name="firefox"
		local docker_img="jlesage/firefox:latest"
		local docker_port=8113
		docker_rum() {
			read -e -p "设置登录密码: " admin_password
			docker run -d --name=${docker_name} --restart=always \
				-p ${docker_port}:5800 \
				-v /home/docker/firefox:/config:rw \
				-e ENABLE_CJK_FONT=1 \
				-e WEB_AUDIO=1 \
				-e VNC_PASSWORD="${admin_password}" \
				${docker_img}
		}
		local docker_describe="是一个运行在 Docker 中的 Firefox 浏览器，支持通过网页直接访问桌面版浏览器界面。"
		local docker_url="项目地址: ${gh_https_url}github.com/jlesage/docker-firefox"
		docker_app
		  ;;
	114)
	  	  moltbot_menu
		  ;;
	115)
	  	  bash <(curl -sL ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/hermes_manager.sh)
		  ;;
	116)
		  bash <(curl -fsSL ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/deepseek_harness_manager.sh)
		  ;;
	119)
		  run_ai_cli_manager claude-code
		  ;;
	120)
		  run_ai_cli_manager codex
		  ;;
	121)
		  run_ai_cli_manager opencode
		  ;;
	122)
		  run_ai_cli_manager antigravity-cli
		  ;;
	123)
		  run_ai_cli_manager cursor
		  ;;
	117)
		local app_id="117"
		local lujing="[ -x /opt/srv-biz/srv-biz ]"
		local panelname="99CDN"
		local panelurl="https://www.99cdn.com/"
		panel_app_install() {
			install curl
			curl -fsSL https://install.99cdn.com | bash
		}
		panel_app_manage() {
			systemctl status srv-biz
		}
		panel_app_uninstall() {
			systemctl stop srv-biz 2>/dev/null || true
			systemctl disable srv-biz 2>/dev/null || true
			rm -rf -- /opt/srv-biz
			rm -f -- /etc/systemd/system/srv-biz.service /usr/lib/systemd/system/srv-biz.service
			/bin/systemctl daemon-reload 2>/dev/null || true
		}
		install_panel
		  ;;
	118)
		local app_id="118"
		local lujing="[ -x /opt/srv-dns/srv-dns ]"
		local panelname="99DNS"
		local panelurl="https://www.99cdn.com/"
		panel_app_install() {
			install curl
			curl -fsSL https://install.99cdn.com/dns | bash
		}
		panel_app_manage() {
			systemctl status srv-dns
		}
		panel_app_uninstall() {
			systemctl stop srv-dns 2>/dev/null || true
			systemctl disable srv-dns 2>/dev/null || true
			rm -rf -- /opt/srv-dns
			rm -f -- /etc/systemd/system/srv-dns.service /usr/lib/systemd/system/srv-dns.service
			/bin/systemctl daemon-reload 2>/dev/null || true
		}
		install_panel
		  ;;
	b)
	  	clear
	  	send_stats "全部应用备份"
	  	local backup_filename="app_$(date +"%Y%m%d%H%M%S").tar.gz"
	  	echo -e "${gl_kjlan}正在备份 $backup_filename ...${gl_bai}"
	  	cd / && tar czvf "$backup_filename" home
	  	while true; do
			clear
			echo "备份文件已创建: /$backup_filename"
			read -e -p "要传送备份数据到远程服务器吗？(Y/N): " choice
			case "$choice" in
			  [Yy])
				kj_ssh_read_host_port "请输入远端服务器IP:  " "目标服务器SSH端口 [默认22]: " "22"
				local remote_ip="$KJ_SSH_HOST"
				local TARGET_PORT="$KJ_SSH_PORT"
				local latest_tar=$(ls -t /app*.tar.gz | head -1)
				if [ -n "$latest_tar" ]; then
				  ssh-keygen -f "/root/.ssh/known_hosts" -R "$remote_ip"
				  sleep 2  # 添加等待时间
				  scp -P "$TARGET_PORT" -o StrictHostKeyChecking=no "$latest_tar" "root@$remote_ip:/"
				  echo "文件已传送至远程服务器/根目录。"
				else
				  echo "未找到要传送的文件。"
				fi
				break
				;;
			  *)
				echo "注意: 目前备份仅包含docker项目，不包含宝塔，1panel等建站面板的数据备份。"
				break
				;;
			esac
	  	done
		  ;;
	r)
	  	root_use
	  	send_stats "全部应用还原"
	  	echo "可用的应用备份"
	  	echo "-------------------------"
	  	ls -lt /app*.gz | awk '{print $NF}'
	  	echo ""
	  	read -e -p  "回车键还原最新的备份，输入备份文件名还原指定的备份，输入0退出：" filename
	  	if [ "$filename" == "0" ]; then
			  break_end
			  linux_panel
	  	fi
	  	# 如果用户没有输入文件名，使用最新的压缩包
	  	if [ -z "$filename" ]; then
			  local filename=$(ls -t /app*.tar.gz | head -1)
	  	fi
	  	if [ -n "$filename" ]; then
		  	  echo -e "${gl_kjlan}正在解压 $filename ...${gl_bai}"
		  	  cd / && tar -xzf "$filename"
			  echo "应用数据已还原，目前请手动进入指定应用菜单，更新应用，即可还原应用。"
	  	else
			  echo "没有找到压缩包。"
	  	fi
		  ;;
	*) return 1 ;;
	esac
}
