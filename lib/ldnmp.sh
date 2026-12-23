#!/bin/bash
# kejilion.sh module: ldnmp
kj_require core || return 1

ldnmp_v() {

	  # 获取nginx版本
	  local nginx_version=$(docker exec nginx nginx -v 2>&1)
	  local nginx_version=$(echo "$nginx_version" | grep -oP "nginx/\K[0-9]+\.[0-9]+\.[0-9]+")
	  echo -n -e "nginx : ${gl_huang}v$nginx_version${gl_bai}"

	  # 获取mysql版本
	  local dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
	  local mysql_version=$(docker exec mysql mysql -u root -p"$dbrootpasswd" -e "SELECT VERSION();" 2>/dev/null | tail -n 1)
	  echo -n -e "            mysql : ${gl_huang}v$mysql_version${gl_bai}"

	  # 获取php版本
	  local php_version=$(docker exec php php -v 2>/dev/null | grep -oP "PHP \K[0-9]+\.[0-9]+\.[0-9]+")
	  echo -n -e "            php : ${gl_huang}v$php_version${gl_bai}"

	  # 获取redis版本
	  local redis_version=$(docker exec redis redis-server -v 2>&1 | grep -oP "v=+\K[0-9]+\.[0-9]+")
	  echo -e "            redis : ${gl_huang}v$redis_version${gl_bai}"

	  echo "------------------------"
	  echo ""

}

install_ldnmp_conf() {
  [ ! -L /home/web ] || return 1
  # Re-entry must preserve the installed stack, database credentials and WAF hooks.
  if [ -e /home/web/docker-compose.yml ] || [ -L /home/web/docker-compose.yml ]; then
    [ -f /home/web/docker-compose.yml ] && [ ! -L /home/web/docker-compose.yml ] || return 1
    if [ -s /home/web/docker-compose.yml ]; then
      [ -f /home/web/nginx.conf ] && [ ! -L /home/web/nginx.conf ] && [ -s /home/web/nginx.conf ] || {
        echo "Existing stack has no usable nginx.conf; restore its configuration before retrying." >&2
        return 1
      }
      return 0
    fi
  fi

  # 创建必要的目录和文件
  cd /home && mkdir -p web/html web/mysql web/certs web/conf.d web/stream.d web/redis web/log/nginx web/letsencrypt && touch web/docker-compose.yml || return 1
  nginx_template_install || return $?
  wget -O /home/web/conf.d/default.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/default10.conf || return 1

  default_server_ssl || return 1

  # 下载 docker-compose.yml 文件并进行替换
  wget -O /home/web/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/LNMP-docker-compose-10.yml || return 1
  dbrootpasswd=$(openssl rand -base64 16) ; dbuse=$(openssl rand -hex 4) ; dbusepasswd=$(openssl rand -base64 8)

  # 在 docker-compose.yml 文件中进行替换
  sed -i "s#webroot#$dbrootpasswd#g" /home/web/docker-compose.yml
  sed -i "s#kejilionYYDS#$dbusepasswd#g" /home/web/docker-compose.yml
  sed -i "s#kejilion#$dbuse#g" /home/web/docker-compose.yml

}

update_docker_compose_with_db_creds() {

  cp /home/web/docker-compose.yml /home/web/docker-compose1.yml

  if ! grep -q "letsencrypt" /home/web/docker-compose.yml; then
	wget -O /home/web/docker-compose.yml ${gh_proxy}raw.githubusercontent.com/kejilion/docker/main/LNMP-docker-compose-10.yml

  	dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose1.yml | tr -d '[:space:]')
  	dbuse=$(grep -oP 'MYSQL_USER:\s*\K.*' /home/web/docker-compose1.yml | tr -d '[:space:]')
  	dbusepasswd=$(grep -oP 'MYSQL_PASSWORD:\s*\K.*' /home/web/docker-compose1.yml | tr -d '[:space:]')

	sed -i "s#webroot#$dbrootpasswd#g" /home/web/docker-compose.yml
	sed -i "s#kejilionYYDS#$dbusepasswd#g" /home/web/docker-compose.yml
	sed -i "s#kejilion#$dbuse#g" /home/web/docker-compose.yml
  fi

  if grep -q "kjlion/nginx:alpine" /home/web/docker-compose1.yml; then
  	sed -i 's|kjlion/nginx:alpine|nginx:alpine|g' /home/web/docker-compose.yml  > /dev/null 2>&1
	sed -i 's|nginx:alpine|kjlion/nginx:alpine|g' /home/web/docker-compose.yml  > /dev/null 2>&1
  fi

}

install_ldnmp() {

	  update_docker_compose_with_db_creds

	  cd /home/web && docker compose up -d
	  sleep 1
	  crontab -l 2>/dev/null | grep -Fvx '0 2 * * * docker exec nginx apk add logrotate && docker exec nginx logrotate -f /etc/logrotate.conf' | crontab -
  	  (crontab -l 2>/dev/null; echo '0 2 * * * docker exec nginx apk add logrotate && docker exec nginx logrotate -f /etc/logrotate.conf') | crontab -

	  fix_phpfpm_conf php
	  fix_phpfpm_conf php74

	  # mysql调优
	  wget -O /home/custom_mysql_config.cnf ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/custom_mysql_config-1.cnf
	  docker cp /home/custom_mysql_config.cnf mysql:/etc/mysql/conf.d/
	  rm -rf /home/custom_mysql_config.cnf



	  restart_ldnmp
	  sleep 2

	  clear
	  echo "LDNMP环境安装完毕"
	  echo "------------------------"
	  ldnmp_v

}

install_certbot() {

	cd ~
	# Never overwrite an unknown installed renewal script before checking it.
	if [ ! -e auto_cert_renewal.sh ] && [ ! -L auto_cert_renewal.sh ]; then
		local renewal_download renewal_digest
		renewal_download=$(mktemp ./auto_cert_renewal.sh.XXXXXX) || return 1
		if ! curl -fsS --max-time 30 -o "$renewal_download" "${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/auto_cert_renewal.sh"; then
			rm -f "$renewal_download"
			return 1
		fi
		renewal_digest=$(sha256sum "$renewal_download" | awk '{print $1}')
		if [ "$renewal_digest" != ffc714440b503d5f8ee082006f31cc0b59b1c3fd8a1d015257a6cf5944153e83 ] &&
		   [ "$renewal_digest" != 3a63b9e0c1557fae9e18983a8eee284476a946a811c11b3076535aab1432e0d0 ]; then
			rm -f "$renewal_download"
			return 1
		fi
		chmod 700 "$renewal_download" && ln "$renewal_download" auto_cert_renewal.sh || { rm -f "$renewal_download"; return 1; }
		rm -f "$renewal_download"
	fi
	kpanel_web_upgrade_certificate_renewal || return 1

	check_crontab_installed
	local cron_job="0 0 * * * ~/auto_cert_renewal.sh"
	crontab -l 2>/dev/null | grep -vF "$cron_job" | crontab -
	(crontab -l 2>/dev/null; echo "$cron_job") | crontab -
	echo "续签任务已更新"
}

kpanel_web_certificate_renewal_header() {
	cat <<'KPANEL_RENEWAL_HEADER'
#!/bin/bash
# KPANEL_WEB_CERTIFICATE_RENEWAL_PROTOCOL_VERSION=1
[ -d /home/web/certs ] && [ ! -L /home/web/certs ] || exit 1
[ ! -L /home/web/certs/.kpanel-certificate.lock ] || exit 1
exec 9>/home/web/certs/.kpanel-certificate.lock || exit 1
flock -w 30 9 || exit 1

# Remember only a pair previously observed in this host's Certbot lineage.
# Certbot's legacy delete-before-issue flow may temporarily remove that lineage.
kpanel_certificate_automatic() (
    local cert="$1" key="$2" proof="${certs_directory}${yuming}.auto-renewal"
    local pair temporary=""
    [ -f "$cert" ] && [ ! -L "$cert" ] && [ -f "$key" ] && [ ! -L "$key" ] || return 1
    [ ! -L "$proof" ] && { [ ! -e "$proof" ] || { [ -f "$proof" ] && [ "$(stat -c %u "$proof")" = 0 ] && [ "$(stat -c %a "$proof")" = 600 ]; }; } || return 1
    pair="$(sha256sum "$cert" | awk '{print $1}') $(sha256sum "$key" | awk '{print $1}')"
    [[ "$pair" =~ ^[a-f0-9]{64}\ [a-f0-9]{64}$ ]] || return 1
    if cmp -s "/etc/letsencrypt/live/$yuming/fullchain.pem" "$cert" && cmp -s "/etc/letsencrypt/live/$yuming/privkey.pem" "$key"; then
        umask 077
        trap 'rm -f -- "$temporary"' EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        temporary=$(mktemp "${proof}.XXXXXX") || return 1
        printf '%s\n' "$pair" > "$temporary" && chmod 600 "$temporary" && mv -f -- "$temporary" "$proof"
    else
        [ -f "$proof" ] && [ "$(wc -c < "$proof")" = 130 ] && [ "$(cat "$proof")" = "$pair" ]
    fi
)

KPANEL_RENEWAL_HEADER
}

kpanel_web_upgrade_certificate_renewal() (
	local renewal=~root/auto_cert_renewal.sh
	[ -e "$renewal" ] || return 0
	command -v pgrep >/dev/null 2>&1 || return 1
	[ -f "$renewal" ] && [ ! -L "$renewal" ] && [ "$(stat -c %u "$renewal")" = 0 ] || return 1
	local mode
	mode=$(stat -c %a "$renewal") || return 1
	(( (8#$mode & 022) == 0 )) || return 1
	local digest
	digest=$(sha256sum "$renewal" | awk '{print $1}')
	if [ "$digest" = 3a63b9e0c1557fae9e18983a8eee284476a946a811c11b3076535aab1432e0d0 ]; then
		! pgrep -f -- "$renewal" >/dev/null 2>&1
		return $?
	fi
	# Recognize exact official revisions, including the first v1 renewal entry
	# and the older entry whose only extra content is commented firewall commands.
	# Never rewrite an unknown locally edited renewal policy.
	case "$digest" in
		ffc714440b503d5f8ee082006f31cc0b59b1c3fd8a1d015257a6cf5944153e83|\
		b117c82fe949d23c745902f633bd343cd13d8a929bb17dd51534fb12af46669d|\
		90ec47433699bc981c5a146b9853ab1ed220540abbb553bd373e87c42615c7d1) ;;
		*) return 1 ;;
	esac
	local temporary
	temporary=$(mktemp "${renewal}.XXXXXX") || return 1
	trap 'rm -f -- "$temporary"' EXIT
	{
		kpanel_web_certificate_renewal_header
		awk '
			$0 == "# 定义证书存储目录" { body=1 }
			!body { next }
			skip { skip--; next }
			$0 == "    # Custom material is renewed by its owner; the PEM files remain the truth." { skip=7; next }
			$0 == "            # if ! iptables -C INPUT -p tcp --dport 80 -j ACCEPT 2>/dev/null; then" { skip=13; next }
			{ print }
			$0 == "    yuming=$(basename \"$cert_file\" \"_cert.pem\")" {
				print "    # Custom material is renewed by its owner; the PEM files remain the truth."
				print "    if [ -e \"${certs_directory}${yuming}.custom\" ] || [ -L \"${certs_directory}${yuming}.custom\" ]; then"
				print "        continue"
				print "    fi"
				print "    if ! kpanel_certificate_automatic \"$cert_file\" \"${certs_directory}${yuming}_key.pem\"; then"
				print "        continue"
				print "    fi"
			}
		' "$renewal"
	} > "$temporary" || return 1
	[ "$(sha256sum "$temporary" | awk '{print $1}')" = 3a63b9e0c1557fae9e18983a8eee284476a946a811c11b3076535aab1432e0d0 ] || return 1
	chmod 700 "$temporary" || return 1
	[ "$(sha256sum "$renewal" | awk '{print $1}')" = "$digest" ] || return 1
	mv -f "$temporary" "$renewal" || return 1
	# An already-running legacy process did not take the new lock. Fail closed
	# before touching certificates; a later attempt can use the upgraded entry.
	if pgrep -f -- "$renewal" >/dev/null 2>&1; then return 1; fi
)

kpanel_web_certificate_pair_valid() {
	local cert_file="${1:-}"
	local key_file="${2:-}"
	local host="${3:-}"
	if [ -z "$cert_file" ] || [ -z "$key_file" ] || [ ! -f "$cert_file" ] || [ ! -f "$key_file" ] ||
		! command -v openssl >/dev/null 2>&1; then
		return 1
	fi
	if ! openssl x509 -in "$cert_file" -noout >/dev/null 2>&1 ||
		! openssl x509 -in "$cert_file" -noout -checkend 0 >/dev/null 2>&1 ||
		! openssl pkey -in "$key_file" -noout -passin pass: >/dev/null 2>&1; then
		return 1
	fi
	local starts
	starts=$(openssl x509 -in "$cert_file" -noout -startdate 2>/dev/null) || return 1
	starts=$(date -u -d "${starts#notBefore=}" +%s 2>/dev/null) || return 1
	[ "$starts" -le "$(date -u +%s)" ] || return 1
	local ipv4_pattern='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
	local ipv6_pattern='^(([0-9A-Fa-f]{1,4}:){1,7}:|([0-9A-Fa-f]{1,4}:){7,7}[0-9A-Fa-f]{1,4}|::1)$'
	if [ -n "$host" ] && [[ ! "$host" =~ $ipv4_pattern && ! "$host" =~ $ipv6_pattern ]]; then
		local host_match
		host_match=$(openssl x509 -in "$cert_file" -noout -checkhost "$host" 2>/dev/null) || return 1
		[[ "$host_match" == *"does match"* ]] || return 1
	fi
	local cert_pub_pem=""
	local cert_pub_der=""
	local key_pub_der=""
	cert_pub_pem=$(mktemp) || return 1
	cert_pub_der=$(mktemp) || { rm -f "$cert_pub_pem"; return 1; }
	key_pub_der=$(mktemp) || { rm -f "$cert_pub_pem" "$cert_pub_der"; return 1; }
	if ! openssl x509 -in "$cert_file" -pubkey -noout >"$cert_pub_pem" 2>/dev/null ||
		! openssl pkey -pubin -in "$cert_pub_pem" -outform DER >"$cert_pub_der" 2>/dev/null ||
		! openssl pkey -in "$key_file" -pubout -outform DER >"$key_pub_der" 2>/dev/null; then
		rm -f "$cert_pub_pem" "$cert_pub_der" "$key_pub_der"
		return 1
	fi
	cmp -s "$cert_pub_der" "$key_pub_der"
	local matched=$?
	rm -f "$cert_pub_pem" "$cert_pub_der" "$key_pub_der"
	return $matched
}

kpanel_web_certificate_available() {
	local live_cert="/etc/letsencrypt/live/$yuming/fullchain.pem"
	local live_key="/etc/letsencrypt/live/$yuming/privkey.pem"
	if kpanel_web_certificate_pair_valid "$live_cert" "$live_key" "$yuming"; then
		return 0
	fi
	kpanel_web_certificate_pair_valid \
		"/home/web/certs/${yuming}_cert.pem" \
		"/home/web/certs/${yuming}_key.pem" \
		"$yuming"
}

kpanel_web_prepare_custom_certificate() (
	set +x
	umask 077
	[[ "${yuming:-}" =~ ^[a-z0-9][a-z0-9.-]*\.[a-z0-9]+$ && "$yuming" != *..* ]] || return 1
	local cert_file="${KJ_WEB_CERTIFICATE_FILE:-}"
	local key_file="${KJ_WEB_PRIVATE_KEY_FILE:-}"
	if [ -z "$cert_file" ] || [ -z "$key_file" ] || [ -L "$cert_file" ] || [ -L "$key_file" ] ||
		[[ "$cert_file" != /* || "$key_file" != /* || "$cert_file" == *..* || "$key_file" == *..* ]]; then
		echo "KPANEL_PROGRESS 100 自定义证书输入路径无效"
		return 1
	fi
	[ -f "$cert_file" ] && [ -f "$key_file" ] &&
	[ "$(wc -c < "$cert_file")" -le 16384 ] && [ "$(wc -c < "$key_file")" -le 8192 ] || return 1
	if ! kpanel_web_certificate_pair_valid "$cert_file" "$key_file" "$yuming"; then
		echo "KPANEL_PROGRESS 100 自定义证书无效或与域名、私钥不匹配"
		return 1
	fi
	local target_dir="/home/web/certs"
	local cert_target="$target_dir/${yuming}_cert.pem"
	local key_target="$target_dir/${yuming}_key.pem"
	if [ -L "$target_dir" ] || { [ -e "$target_dir" ] && [ ! -d "$target_dir" ]; } ||
		[ -L "$cert_target" ] || [ -L "$key_target" ]; then
		echo "KPANEL_PROGRESS 100 目标证书路径不安全"
		return 1
	fi
	mkdir -p "$target_dir" || return 1
	kpanel_web_upgrade_certificate_renewal || return 1
	[ ! -L "$target_dir/.kpanel-certificate.lock" ] || return 1
	exec 9>"$target_dir/.kpanel-certificate.lock" || return 1
	flock -w 10 9 || return 1
	# Creation must not overwrite an existing serving pair. Existing TLS sites use
	# the versioned replacement transaction instead.
	[ ! -e "$cert_target" ] && [ ! -e "$key_target" ] && [ ! -e "$target_dir/${yuming}.custom" ] && [ ! -L "$target_dir/${yuming}.custom" ] || return 1
	local cert_tmp=""
	local key_tmp=""
	local policy_tmp="" committed=0
	kpanel_web_cleanup_created_certificate() {
		local status=$?
		trap - EXIT INT TERM
		if [ "$committed" = 0 ]; then
			# Links identify this transaction's files even if interrupted inside ln.
			if [ -n "$cert_tmp" ] && [ ! -L "$cert_target" ] && [ "$cert_tmp" -ef "$cert_target" ]; then rm -f -- "$cert_target" || status=1; fi
			if [ -n "$key_tmp" ] && [ ! -L "$key_target" ] && [ "$key_tmp" -ef "$key_target" ]; then rm -f -- "$key_target" || status=1; fi
			if [ -n "$policy_tmp" ] && [ ! -L "$target_dir/${yuming}.custom" ] && [ "$policy_tmp" -ef "$target_dir/${yuming}.custom" ]; then rm -f -- "$target_dir/${yuming}.custom" || status=1; fi
		fi
		rm -f -- "$cert_tmp" "$key_tmp" "$policy_tmp" || status=1
		exit "$status"
	}
	trap kpanel_web_cleanup_created_certificate EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	cert_tmp=$(mktemp "$target_dir/.kpanel-${yuming}.cert.XXXXXX") || return 1
	key_tmp=$(mktemp "$target_dir/.kpanel-${yuming}.key.XXXXXX") || return 1
	chmod 600 "$cert_tmp" "$key_tmp" || return 1
	if ! cp "$cert_file" "$cert_tmp" || ! cp "$key_file" "$key_tmp" ||
		! chmod 644 "$cert_tmp" || ! chmod 600 "$key_tmp" ||
		! ln "$cert_tmp" "$cert_target"; then
		echo "KPANEL_PROGRESS 100 写入自定义证书失败"
		return 1
	fi
	ln "$key_tmp" "$key_target" || return 1
	policy_tmp=$(mktemp "$target_dir/.kpanel-policy.XXXXXX") || return 1
	if ! printf 'custom-v1\n' > "$policy_tmp" || ! ln "$policy_tmp" "$target_dir/${yuming}.custom"; then
		return 1
	fi
	committed=1
	return 0
)

kpanel_web_replace_certificate_transaction() (
	set +x
	umask 077
	local domain="${1:-}" config_hash="${2:-}" cert_hash="${3:-}" key_hash="${4:-}"
	[[ $# == 4 && "$domain" =~ ^[a-z0-9][a-z0-9.-]*\.[a-z0-9]+$ && "$domain" != *..* ]] || exit 2
	[[ "$config_hash" =~ ^[a-f0-9]{64}$ && "$cert_hash" =~ ^[a-f0-9]{64}$ && "$key_hash" =~ ^[a-f0-9]{64}$ ]] || exit 2
	local dir=/home/web/certs config="/home/web/conf.d/$domain.conf"
	local cert="$dir/${domain}_cert.pem" key="$dir/${domain}_key.pem"
	local policy="$dir/${domain}.custom" had_policy=0
	if [ -e "$policy" ] || [ -L "$policy" ]; then
		[ -f "$policy" ] && [ ! -L "$policy" ] && [ "$(cat "$policy")" = custom-v1 ] || exit 2
		had_policy=1
	fi
	local source_cert="${KJ_WEB_CERTIFICATE_FILE:-}" source_key="${KJ_WEB_PRIVATE_KEY_FILE:-}"
	local path
	for path in /home /home/web /home/web/conf.d "$dir"; do
		[ -d "$path" ] && [ ! -L "$path" ] || exit 2
	done
	for path in "$config" "$cert" "$key" "$source_cert" "$source_key"; do
		[[ "$path" == /* ]] && [ -f "$path" ] && [ ! -L "$path" ] || exit 2
	done
	[ "$(wc -c < "$source_cert")" -le 16384 ] && [ "$(wc -c < "$source_key")" -le 8192 ] || exit 2
	kpanel_web_certificate_pair_valid "$source_cert" "$source_key" "$domain" || exit 2
	# Existing script TLS directives must already refer to this exact pair.
	awk -v cert="/etc/nginx/certs/${domain}_cert.pem;" -v key="/etc/nginx/certs/${domain}_key.pem;" '
		$1 == "ssl_certificate" { if ($2 != cert || NF != 2) bad=1; c++ }
		$1 == "ssl_certificate_key" { if ($2 != key || NF != 2) bad=1; k++ }
		END { exit (bad || !c || !k) }
	' "$config" || exit 2
	kpanel_web_upgrade_certificate_renewal || { echo 'KPANEL_CERTIFICATE renewal_adapter_unavailable'; exit 2; }
	[ ! -L "$dir/.kpanel-certificate.lock" ] || exit 2
	exec 9>"$dir/.kpanel-certificate.lock" || exit 1
	flock -w 10 9 || exit 1
	local expected new_cert_hash new_key_hash
	expected=$(printf '%s\n%s\n%s' "$config_hash" "$cert_hash" "$key_hash")
	local actual
	actual=$(sha256sum "$config" "$cert" "$key" | awk '{print $1}')
	[ "$actual" = "$expected" ] || { echo 'KPANEL_CERTIFICATE conflict'; exit 3; }
	docker exec nginx nginx -t >/dev/null 2>&1 || exit 1
	local work
	work=$(mktemp -d "$dir/.kpanel-certificate.XXXXXX") || exit 1
	local published=0 committed=0 retain=0
	cleanup_certificate_transaction() {
		local status=$?
		trap - EXIT INT TERM
		if [ "$published" = 1 ] && [ "$committed" = 0 ]; then
			if { [ "$(sha256sum "$cert" | awk '{print $1}')" = "$new_cert_hash" ] || [ "$(sha256sum "$cert" | awk '{print $1}')" = "$cert_hash" ]; } &&
			   { [ "$(sha256sum "$key" | awk '{print $1}')" = "$new_key_hash" ] || [ "$(sha256sum "$key" | awk '{print $1}')" = "$key_hash" ]; } &&
			   [ ! -L "$cert" ] && [ ! -L "$key" ]; then
				if ! mv -f "$work/old-cert" "$cert" || ! mv -f "$work/old-key" "$key" ||
				   ! docker exec nginx nginx -t >/dev/null 2>&1 || ! docker exec nginx nginx -s reload >/dev/null 2>&1; then
					retain=1
				fi
				if [ "$had_policy" = 0 ] && [ ! -L "$policy" ] && [ "$(cat "$policy" 2>/dev/null)" = custom-v1 ] &&
				   [ "$(sha256sum "$cert" | awk '{print $1}')" = "$cert_hash" ] && [ "$(sha256sum "$key" | awk '{print $1}')" = "$key_hash" ]; then rm -f "$policy"; fi
			else
				retain=1
			fi
		fi
		if [ "$retain" = 1 ]; then
			echo 'KPANEL_CERTIFICATE needs_attention'
			status=4
		else
			rm -rf -- "$work"
		fi
		exit "$status"
	}
	trap cleanup_certificate_transaction EXIT
	trap 'exit 1' INT TERM
	cp -p "$cert" "$work/old-cert" && cp -p "$key" "$work/old-key" || exit 1
	cp "$source_cert" "$work/new-cert" && cp "$source_key" "$work/new-key" || exit 1
	chmod 644 "$work/new-cert" && chmod 600 "$work/new-key" || exit 1
	new_cert_hash=$(sha256sum "$work/new-cert" | awk '{print $1}')
	new_key_hash=$(sha256sum "$work/new-key" | awk '{print $1}')
	actual=$(sha256sum "$config" "$cert" "$key" | awk '{print $1}')
	[ "$actual" = "$expected" ] || { echo 'KPANEL_CERTIFICATE conflict'; exit 3; }
	published=1
	if [ "$had_policy" = 0 ]; then
		printf 'custom-v1\n' > "$work/policy" && mv -n "$work/policy" "$policy" || exit 1
	fi
	mv -f "$work/new-cert" "$cert" && mv -f "$work/new-key" "$key" || exit 1
	docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1 || exit 1
	[ "$(sha256sum "$config" | awk '{print $1}')" = "$config_hash" ] &&
	[ "$(sha256sum "$cert" | awk '{print $1}')" = "$new_cert_hash" ] &&
	[ "$(sha256sum "$key" | awk '{print $1}')" = "$new_key_hash" ] &&
	[ ! -L "$policy" ] && [ "$(cat "$policy")" = custom-v1 ] || exit 1
	committed=1
	echo "KPANEL_CERTIFICATE replaced $domain"
)

kpanel_web_replace_certificate() (
	# Only the Agent opts in to disposal of its dedicated staging directory.
	local ephemeral=""
	trap 'exit 1' INT TERM
	if [ "${KJ_WEB_CERTIFICATE_EPHEMERAL:-0}" = 1 ]; then
		ephemeral=$(dirname "${KJ_WEB_CERTIFICATE_FILE:-}")
		[[ "$ephemeral" == /*/certificate-replace-* && "${KJ_WEB_CERTIFICATE_FILE:-}" = "$ephemeral/certificate.pem" && "${KJ_WEB_PRIVATE_KEY_FILE:-}" = "$ephemeral/private-key.pem" ]] || exit 2
		[ -d "$ephemeral" ] && [ ! -L "$ephemeral" ] && [ "$(stat -c %u "$ephemeral")" = 0 ] && [ "$(stat -c %a "$ephemeral")" = 700 ] || exit 2
		trap 'rm -f -- "$ephemeral/certificate.pem" "$ephemeral/private-key.pem"; rmdir -- "$ephemeral" 2>/dev/null || true' EXIT
	fi
	kpanel_web_replace_certificate_transaction "$@"
)

kpanel_web_force_renew_certificate() (
	set +x
	umask 077
	local yuming="${1:-}"
	[[ "$yuming" =~ ^[a-z0-9][a-z0-9.-]*\.[a-z0-9]+$ && "$yuming" != *..* && ! "$yuming" =~ ^[0-9.]+$ ]] || { echo 'KPANEL_CERTIFICATE invalid'; return 2; }
	local dir=/home/web/certs config="/home/web/conf.d/$yuming.conf"
	local cert="$dir/${yuming}_cert.pem" key="$dir/${yuming}_key.pem"
	local path
	for path in /home /home/web /home/web/conf.d "$dir"; do
		[ -d "$path" ] && [ ! -L "$path" ] || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	done
	for path in "$config" "$cert" "$key"; do
		[ -f "$path" ] && [ ! -L "$path" ] || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	done
	if [ -e "$dir/${yuming}.custom" ] || [ -L "$dir/${yuming}.custom" ]; then
		echo 'KPANEL_CERTIFICATE custom'; return 2
	fi
	# Never replace material this tool did not obtain from Let's Encrypt.
	openssl x509 -in "$cert" -noout -issuer 2>/dev/null | grep -qF "Let's Encrypt" || { echo 'KPANEL_CERTIFICATE not_managed'; return 2; }
	# Legacy cron workers do not take the certificate lock. Upgrade only known
	# renewal scripts and reject unknown policies or an already-running worker.
	kpanel_web_upgrade_certificate_renewal || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	# Standalone validation needs port 80; the running Nginx container is the only holder.
	docker ps -q --filter name='^/nginx$' 2>/dev/null | grep -q . || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	command -v flock >/dev/null 2>&1 || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	[ ! -L "$dir/.kpanel-certificate.lock" ] || { echo 'KPANEL_CERTIFICATE unavailable'; return 2; }
	exec 9>"$dir/.kpanel-certificate.lock" || return 1
	flock -w 10 9 || { echo 'KPANEL_CERTIFICATE busy'; return 5; }

	local live_cert="/etc/letsencrypt/live/$yuming/fullchain.pem"
	local live_key="/etc/letsencrypt/live/$yuming/privkey.pem"
	local old_cert_hash old_key_hash work="" nginx_stopped=0 nginx_serving_new=0 published=0 retain=0 receipt='KPANEL_CERTIFICATE failed'
	old_cert_hash=$(sha256sum "$cert" | awk '{print $1}') || return 1
	old_key_hash=$(sha256sum "$key" | awk '{print $1}') || return 1
	kpanel_web_force_renew_cleanup() {
		local status=$?
		trap - EXIT INT TERM
		if [ "$published" = 1 ] && [ "$receipt" != "KPANEL_CERTIFICATE renewed $yuming" ] && [ -n "$work" ]; then
			if [ ! -L "$cert" ] && [ ! -L "$key" ] &&
			   mv -f "$work/old-cert" "$cert" && mv -f "$work/old-key" "$key"; then
				published=0
			else
				retain=1
			fi
		fi
		# A server that already loaded the rejected pair must return to the old one.
		if [ "$retain" = 0 ] && [ "$nginx_serving_new" = 1 ] &&
		   ! { docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1; }; then retain=1; fi
		if [ "$nginx_stopped" = 1 ] && ! docker start nginx >/dev/null 2>&1; then retain=1; fi
		if [ "$retain" = 1 ]; then
			echo 'KPANEL_CERTIFICATE needs_attention'
			status=4
		else
			[ -z "$work" ] || rm -rf -- "$work"
			echo "$receipt"
		fi
		exit "$status"
	}
	trap kpanel_web_force_renew_cleanup EXIT
	trap 'exit 1' INT TERM
	work=$(mktemp -d "$dir/.kpanel-renew.XXXXXX") || return 1
	docker stop nginx >/dev/null 2>&1 || return 1
	nginx_stopped=1
	timeout 300 docker run --rm -p 80:80 -v /etc/letsencrypt/:/etc/letsencrypt certbot/certbot certonly --standalone --cert-name "$yuming" -d "$yuming" --email your@email.com --agree-tos --no-eff-email --force-renewal --key-type ecdsa >/dev/null 2>&1 || return 1
	kpanel_web_certificate_pair_valid "$live_cert" "$live_key" "$yuming" || return 1
	[ "$(sha256sum "$live_cert" | awk '{print $1}')" != "$old_cert_hash" ] || return 1
	cp -p "$cert" "$work/old-cert" && cp -p "$key" "$work/old-key" || return 1
	cp "$live_cert" "$work/new-cert" && cp "$live_key" "$work/new-key" || return 1
	chmod 644 "$work/new-cert" && chmod 600 "$work/new-key" || return 1
	[ "$(sha256sum "$cert" | awk '{print $1}')" = "$old_cert_hash" ] && [ "$(sha256sum "$key" | awk '{print $1}')" = "$old_key_hash" ] || return 1
	published=1
	mv -f "$work/new-cert" "$cert" && mv -f "$work/new-key" "$key" || return 1
	docker start nginx >/dev/null 2>&1 || return 1
	nginx_stopped=0
	nginx_serving_new=1
	docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1 || return 1
	published=0
	receipt="KPANEL_CERTIFICATE renewed $yuming"
	return 0
)

install_ssltls() {
	if kpanel_web_http_mode; then return 0; fi
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system install_ssltls "$@"; return $?
	fi
	  docker stop nginx > /dev/null 2>&1
	  cd ~

	  if [ -n "${KJ_WEB_CERTIFICATE_FILE:-}" ] || [ -n "${KJ_WEB_PRIVATE_KEY_FILE:-}" ]; then
		  if ! kpanel_web_prepare_custom_certificate; then
			  docker start nginx > /dev/null 2>&1
			  if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ]; then
				  exit 1
			  fi
			  return 1
		  fi
		  docker start nginx > /dev/null 2>&1 || return 1
		  return 0
	  fi

	  local live_cert="/etc/letsencrypt/live/$yuming/fullchain.pem"
	  local live_key="/etc/letsencrypt/live/$yuming/privkey.pem"
	  local source_cert=""
	  local source_key=""
	  if kpanel_web_certificate_pair_valid "/home/web/certs/${yuming}_cert.pem" "/home/web/certs/${yuming}_key.pem" "$yuming"; then
		  docker start nginx > /dev/null 2>&1 || return 1
		  return 0
	  elif [ -e "/home/web/certs/${yuming}.custom" ]; then
		  echo "自定义证书已失效，请提供新的证书材料"
		  docker start nginx > /dev/null 2>&1
		  return 1
	  elif kpanel_web_certificate_pair_valid "$live_cert" "$live_key" "$yuming"; then
		  source_cert="$live_cert"
		  source_key="$live_key"
	  else
		  local ipv4_pattern='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
		  local ipv6_pattern='^(([0-9A-Fa-f]{1,4}:){1,7}:|([0-9A-Fa-f]{1,4}:){7,7}[0-9A-Fa-f]{1,4}|::1)$'
		  if [[ ($yuming =~ $ipv4_pattern || $yuming =~ $ipv6_pattern) ]]; then
			  mkdir -p "/etc/letsencrypt/live/$yuming/" || return 1
			  if command -v dnf &>/dev/null || command -v yum &>/dev/null; then
				  openssl req -x509 -nodes -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -keyout "/etc/letsencrypt/live/$yuming/privkey.pem" -out "/etc/letsencrypt/live/$yuming/fullchain.pem" -days 5475 -subj "/CN=$yuming" -addext "subjectAltName=IP:$yuming"
			  else
				  openssl genpkey -algorithm Ed25519 -out "/etc/letsencrypt/live/$yuming/privkey.pem"
				openssl req -x509 -key "/etc/letsencrypt/live/$yuming/privkey.pem" -out "/etc/letsencrypt/live/$yuming/fullchain.pem" -days 5475 -subj "/CN=$yuming" -addext "subjectAltName=IP:$yuming"
			  fi
		  else
			  docker run --rm -p 80:80 -v /etc/letsencrypt/:/etc/letsencrypt certbot/certbot certonly --standalone -d "$yuming" --email your@email.com --agree-tos --no-eff-email --force-renewal --key-type ecdsa
		  fi
		  if kpanel_web_certificate_pair_valid "$live_cert" "$live_key" "$yuming"; then
			  source_cert="$live_cert"
			  source_key="$live_key"
		  fi
	  fi
	  if [ -z "$source_cert" ] || [ -z "$source_key" ]; then
		  docker start nginx > /dev/null 2>&1
		  return 1
	  fi
	  mkdir -p /home/web/certs/ || { docker start nginx > /dev/null 2>&1; return 1; }
	  if ! cp "$source_cert" "/home/web/certs/${yuming}_cert.pem" > /dev/null 2>&1 ||
		  ! cp "$source_key" "/home/web/certs/${yuming}_key.pem" > /dev/null 2>&1; then
		  docker start nginx > /dev/null 2>&1
		  return 1
	  fi

	  docker start nginx > /dev/null 2>&1 || return 1
}

install_ssltls_text() {
	echo -e "${gl_huang}$yuming 公钥信息${gl_bai}"
	cat /etc/letsencrypt/live/$yuming/fullchain.pem
	echo ""
	echo -e "${gl_huang}$yuming 私钥信息${gl_bai}"
	cat /etc/letsencrypt/live/$yuming/privkey.pem
	echo ""
	echo -e "${gl_huang}证书存放路径${gl_bai}"
	echo "公钥: /etc/letsencrypt/live/$yuming/fullchain.pem"
	echo "私钥: /etc/letsencrypt/live/$yuming/privkey.pem"
	echo ""
}

add_ssl() {
if [ "${KJ_WEB_FORCE_RENEW:-0}" = "1" ]; then
	kpanel_web_force_renew_certificate "${1:-}"
	return $?
fi
echo -e "${gl_huang}快速申请SSL证书，过期前自动续签${gl_bai}"
yuming="${1:-}"
if [ -z "$yuming" ]; then
	add_yuming
fi
install_docker
install_certbot
docker run --rm -v /etc/letsencrypt/:/etc/letsencrypt certbot/certbot delete --cert-name "$yuming" -n 2>/dev/null
install_ssltls
certs_status
install_ssltls_text
ssl_ps
}

ssl_ps() {
	echo -e "${gl_huang}已申请的证书到期情况${gl_bai}"
	echo "站点信息                      证书到期时间"
	echo "------------------------"
	for cert_dir in /etc/letsencrypt/live/*; do
	  local cert_file="$cert_dir/fullchain.pem"
	  if [ -f "$cert_file" ]; then
		local domain=$(basename "$cert_dir")
		local expire_date=$(openssl x509 -noout -enddate -in "$cert_file" | awk -F'=' '{print $2}')
		local formatted_date=$(date -d "$expire_date" '+%Y-%m-%d')
		printf "%-30s%s\n" "$domain" "$formatted_date"
	  fi
	done
	echo ""
}

default_server_ssl() {
install openssl

if command -v dnf &>/dev/null || command -v yum &>/dev/null; then
	openssl req -x509 -nodes -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -keyout /home/web/certs/default_server.key -out /home/web/certs/default_server.crt -days 5475 -subj "/C=US/ST=State/L=City/O=Organization/OU=Organizational Unit/CN=Common Name"
else
	openssl genpkey -algorithm Ed25519 -out /home/web/certs/default_server.key
	openssl req -x509 -key /home/web/certs/default_server.key -out /home/web/certs/default_server.crt -days 5475 -subj "/C=US/ST=State/L=City/O=Organization/OU=Organizational Unit/CN=Common Name"
fi

openssl rand -out /home/web/certs/ticket12.key 48
openssl rand -out /home/web/certs/ticket13.key 80

}

kpanel_app_write_imported_certificate() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system kpanel_app_write_imported_certificate "$@"; return $?
	fi
	printf '%s' "$cert_content" > "$cert_file" &&
	printf '%s' "$key_content" > "$key_file" &&
	chmod 644 "$cert_file" && chmod 600 "$key_file"
}

certs_status() {
	if kpanel_web_http_mode; then return 0; fi

	sleep 1

	if kpanel_web_certificate_available; then
		send_stats "域名证书可用"
	else
		send_stats "域名证书申请失败"
		if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ] &&
			! kpanel_web_interactive; then
			echo "KPANEL_PROGRESS 100 域名证书申请失败，请检查 DNS、80/443 端口和签发限额"
			return 1
		fi
		echo -e "${gl_hong}注意: ${gl_bai}证书申请失败，请检查以下可能原因并重试："
		echo -e "1. 域名拼写错误 ➠ 请检查域名输入是否正确"
		echo -e "2. DNS解析问题 ➠ 确认域名已正确解析到本服务器IP"
		echo -e "3. 网络配置问题 ➠ 如使用Cloudflare Warp等虚拟网络请暂时关闭"
		echo -e "4. 防火墙限制 ➠ 检查80/443端口是否开放，确保验证可访问"
		echo -e "5. 申请次数超限 ➠ Let's Encrypt有每周限额(5次/域名/周)"
		echo -e "6. 国内备案限制 ➠ 中国大陆环境请确认域名是否备案"
		echo "------------------------"
		echo "1. 重新申请        2. 导入已有证书        0. 退出"
		echo "------------------------"
		read -e -p "请输入你的选择: " sub_choice
		case $sub_choice in
	  	  1)
	  	  	send_stats "重新申请"
		  	echo "请再次尝试部署 $webname"
		  	add_yuming
		  	install_ssltls
		  	certs_status

	  		  ;;
	  	  2)
	  	  	send_stats "导入已有证书"

			# 定义文件路径
			local cert_file="/home/web/certs/${yuming}_cert.pem"
			local key_file="/home/web/certs/${yuming}_key.pem"

			mkdir -p /home/web/certs

			# 1. 输入证书 (ECC 和 RSA 证书开头都是 BEGIN CERTIFICATE)
			echo "请粘贴 证书 (CRT/PEM) 内容 (按两次回车结束)："
			local cert_content=""
			while IFS= read -r line; do
				[[ -z "$line" && "$cert_content" == *"-----BEGIN"* ]] && break
				cert_content+="${line}"$'\n'
			done

			# 2. 输入私钥 (兼容 RSA, ECC, PKCS#8)
			echo "请粘贴 证书私钥 (Private Key) 内容 (按两次回车结束)："
			local key_content=""
			while IFS= read -r line; do
				[[ -z "$line" && "$key_content" == *"-----BEGIN"* ]] && break
				key_content+="${line}"$'\n'
			done

			# 3. 智能校验
			# 只要包含 "BEGIN CERTIFICATE" 和 "PRIVATE KEY" 即可通过
			if [[ "$cert_content" == *"-----BEGIN CERTIFICATE-----"* && "$key_content" == *"PRIVATE KEY-----"* ]]; then
				kpanel_app_write_imported_certificate || return $?

				# 识别当前证书类型并显示
				if [[ "$key_content" == *"EC PRIVATE KEY"* ]]; then
					echo "检测到 ECC 证书已成功保存。"
				else
					echo "检测到 RSA 证书已成功保存。"
				fi
				auth_method="ssl_imported"
			else
				echo "错误：无效的证书或私钥格式！"
				certs_status
			fi
	  		  ;;
	  	  *)
		  	  exit
	  		  ;;
		esac
	fi

}

repeat_add_yuming() {
if [ -e /home/web/conf.d/$yuming.conf ]; then
  send_stats "域名重复使用"
  if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ]; then
	echo "KPANEL_PROGRESS 100 域名已存在，拒绝覆盖 kejilion.sh 或 KPanel 的现有产物"
	return 1
  fi
  web_del "${yuming}" > /dev/null 2>&1
fi

}

add_yuming() {
	  if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ]; then
		  yuming="${KJ_WEB_DOMAIN:-}"
		  if [ -z "$yuming" ] || [ ${#yuming} -gt 253 ] ||
			  ! printf '%s' "$yuming" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$'; then
			  echo "KPANEL_PROGRESS 100 KJ_WEB_DOMAIN 不是有效的域名"
			  return 1
		  fi
		  return 0
	  fi
	  ip_address
	  echo -e "先将域名解析到本机IP: ${gl_huang}$ipv4_address  $ipv6_address${gl_bai}"
	  read -e -p "请输入你的IP或者解析过的域名: " yuming
}

check_ip_and_get_access_port() {
	access_port=""
	if kpanel_web_http_mode; then access_port=""; return 0; fi
	local yuming="$1"

	local ipv4_pattern='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
	local ipv6_pattern='^(([0-9A-Fa-f]{1,4}:){1,7}:|([0-9A-Fa-f]{1,4}:){7,7}[0-9A-Fa-f]{1,4}|::1)$'

	if [[ "$yuming" =~ $ipv4_pattern || "$yuming" =~ $ipv6_pattern ]]; then
		echo "IP 访问默认启用 HTTPS，未提供证书时自动生成自签名证书。"
		read -e -p "请输入 HTTPS 访问/监听端口，回车默认使用 443: " access_port || return 1
		access_port=${access_port:-443}
		if [[ ! "$access_port" =~ ^[1-9][0-9]{0,4}$ ]] || [ "$access_port" -gt 65535 ]; then
			echo "无效端口，请输入 1-65535 之间的整数。" >&2
			access_port=""
			return 1
		fi
	fi
}

update_nginx_listen_port() {
	local yuming="$1"
	local access_port="$2"
	local conf="${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/${yuming}.conf}"

	# 如果 access_port 为空，则跳过
	[ -z "$access_port" ] && return 0
	if [[ ! "$access_port" =~ ^[1-9][0-9]{0,4}$ ]] || [ "$access_port" -gt 65535 ]; then
		echo "无效的 HTTPS 监听端口。" >&2
		return 1
	fi

	# 删除所有 listen 行
	sed -i '/^[[:space:]]*listen[[:space:]]\+/d' "$conf" || return 1
	# 此监听使用 TCP TLS，不再声明模板中固定 443 端口的 HTTP/3 服务。
	sed -i '/^[[:space:]]*add_header[[:space:]]\+Alt-Svc[[:space:]]/d' "$conf" || return 1

	# 在 server { 后插入新的 listen
	sed -i "/server {/a\\
	listen ${access_port} ssl;\\
	listen [::]:${access_port} ssl;
" "$conf"
}

add_db() {
	  dbname=$(echo "$yuming" | sed -e 's/[^A-Za-z0-9]/_/g')
	  dbname="${dbname}"

	  dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
	  dbuse=$(grep -oP 'MYSQL_USER:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
	  dbusepasswd=$(grep -oP 'MYSQL_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
	  docker exec mysql mysql -u root -p"$dbrootpasswd" -e "CREATE DATABASE $dbname; GRANT ALL PRIVILEGES ON $dbname.* TO \"$dbuse\"@\"%\";"
}

ldnmp_site_domain_is_safe() {
	  local site_domain="${1:-}"
	  case "$site_domain" in
		  ""|"."|".."|*/*)
			  echo "无效的站点目录名称: $site_domain" >&2
			  return 1
			  ;;
	  esac
}

prepare_ldnmp_site_root() {
	  local site_domain="${1:-}"
	  ldnmp_site_domain_is_safe "$site_domain" || return 1
	  command mkdir -p -- "${ldnmp_web_root_base}/${site_domain}" &&
	  command chmod 0755 -- "$ldnmp_web_root_base" "${ldnmp_web_root_base}/${site_domain}"
}

normalize_ldnmp_site_permissions() {
	  local site_domain="${1:-}"
	  local site_root
	  ldnmp_site_domain_is_safe "$site_domain" || return 1
	  site_root="${ldnmp_web_root_base}/${site_domain}"
	  [ -d "$site_root" ] || {
		  echo "站点目录不存在: $site_root" >&2
		  return 1
	  }

	  find "$site_root" -type d -exec chmod u+rwx,go+rx,go-w {} + &&
	  find "$site_root" -type f -exec chmod u+rw,go+r,go-w {} +
}

restart_ldnmp() {
	  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] && [ "${KJ_WEB_ACCESS_PASSWORD_APPLIED:-0}" = 1 ]; then
		  kpanel_web_confirm_created_access || return 1
	  fi
	  if ! shared_waf_refresh; then
		  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] && [ "${KJ_WEB_ACCESS_PASSWORD_APPLIED:-0}" = 1 ]; then
			  kpanel_web_confirm_created_access || true
		  fi
		  return 1
	  fi
	  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] && [ "${KJ_WEB_ACCESS_PASSWORD_APPLIED:-0}" = 1 ]; then
		  kpanel_web_confirm_created_access || return 1
	  fi
	  docker exec nginx chown -R nginx:nginx /var/www/html > /dev/null 2>&1
	  docker exec nginx mkdir -p /var/cache/nginx/proxy > /dev/null 2>&1
	  docker exec nginx mkdir -p /var/cache/nginx/fastcgi > /dev/null 2>&1
	  docker exec nginx chown -R nginx:nginx /var/cache/nginx/proxy > /dev/null 2>&1
	  docker exec nginx chown -R nginx:nginx /var/cache/nginx/fastcgi > /dev/null 2>&1
	  docker exec php chown -R www-data:www-data /var/www/html > /dev/null 2>&1
	  docker exec php74 chown -R www-data:www-data /var/www/html > /dev/null 2>&1
	  if ! (cd /home/web && docker compose restart); then
		  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] && [ "${KJ_WEB_ACCESS_PASSWORD_APPLIED:-0}" = 1 ]; then
			  kpanel_web_confirm_created_access || true
		  fi
		  return 1
	  fi
	  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] && [ "${KJ_WEB_ACCESS_PASSWORD_APPLIED:-0}" = 1 ]; then
		  kpanel_web_confirm_created_access || return 1
	  fi


}

nginx_wait_ready() {
  local attempt
  for attempt in {1..20}; do
    if docker exec nginx nginx -t >/dev/null 2>&1 && docker top nginx -eo pid,args | grep -q 'nginx: worker process'; then return 0; fi
    sleep 1
  done
  return 1
}

nginx_install_update_dependencies() {
	install python3 || return $?
	if ! command -v flock >/dev/null 2>&1; then
		install util-linux || return $?
	fi
}

nginx_upgrade() {
  nginx_update_transaction nginx
}

ldnmp_upgrade_all() {
  nginx_update_transaction all "$@"
}

phpmyadmin_upgrade() {
  local ldnmp_pods="phpmyadmin"
  local local docker_port=8877
  local dbuse=$(grep -oP 'MYSQL_USER:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
  local dbusepasswd=$(grep -oP 'MYSQL_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')

  cd /home/web/
  docker rm -f $ldnmp_pods > /dev/null 2>&1
  docker images --filter=reference="$ldnmp_pods*" -q | xargs docker rmi > /dev/null 2>&1
  curl -sS -O ${gh_proxy}raw.githubusercontent.com/kejilion/docker/refs/heads/main/docker-compose.phpmyadmin.yml
  docker compose -f docker-compose.phpmyadmin.yml up -d
  clear
  ip_address

  check_docker_app_ip
  echo "登录信息: "
  echo "用户名: $dbuse"
  echo "密码: $dbusepasswd"
  echo
  send_stats "启动$ldnmp_pods"
}

cf_purge_cache() {
  local CONFIG_FILE="/home/web/config/cf-purge-cache.txt"
  local API_TOKEN
  local EMAIL
  local ZONE_IDS

  # 检查配置文件是否存在
  if [ -f "$CONFIG_FILE" ]; then
	# 从配置文件读取 API_TOKEN 和 zone_id
	read API_TOKEN EMAIL ZONE_IDS < "$CONFIG_FILE"
	# 将 ZONE_IDS 转换为数组
	ZONE_IDS=($ZONE_IDS)
  else
	# 提示用户是否清理缓存
	read -e -p "需要清理 Cloudflare 的缓存吗？（y/n）: " answer
	if [[ "$answer" == "y" ]]; then
	  echo "CF信息保存在$CONFIG_FILE，可以后期修改CF信息"
	  read -e -p "请输入你的 API_TOKEN: " API_TOKEN
	  read -e -p "请输入你的CF用户名: " EMAIL
	  read -e -p "请输入 zone_id（多个用空格分隔）: " -a ZONE_IDS

	  mkdir -p /home/web/config/
	  echo "$API_TOKEN $EMAIL ${ZONE_IDS[*]}" > "$CONFIG_FILE"
	fi
  fi

  # 循环遍历每个 zone_id 并执行清除缓存命令
  for ZONE_ID in "${ZONE_IDS[@]}"; do
	echo "正在清除缓存 for zone_id: $ZONE_ID"
	curl -X POST "https://api.cloudflare.com/client/v4/zones/$ZONE_ID/purge_cache" \
	-H "X-Auth-Email: $EMAIL" \
	-H "X-Auth-Key: $API_TOKEN" \
	-H "Content-Type: application/json" \
	--data '{"purge_everything":true}'
  done

  echo "缓存清除请求已发送完毕。"
}

web_cache() {
  shared_waf_refresh || return 1
  send_stats "清理站点缓存"
  cf_purge_cache
  cd /home/web && docker compose restart
}

web_del() {

	send_stats "删除站点数据"
	local -a yuming_list=()
	if [ "$#" -gt 0 ]; then
		yuming_list=("$@")
	else
		local yuming_input=""
		read -e -p "删除站点数据，请输入你的域名（多个域名用空格隔开）: " yuming_input
		if [[ -z "$yuming_input" ]]; then
			return
		fi
		read -r -a yuming_list <<< "$yuming_input"
	fi

	kpanel_app_delete_sites "${yuming_list[@]}"
}

kpanel_app_delete_sites() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system kpanel_app_delete_sites "$@"; return $?
	fi
	local -a yuming_list=("$@")
	local action_status=0
	for yuming in "${yuming_list[@]}"; do
		if [ -z "$yuming" ] || [ "${#yuming}" -gt 253 ] ||
			! printf '%s' "$yuming" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$'; then
			echo "无效域名，拒绝删除: $yuming"
			action_status=1
			continue
		fi

		echo "正在删除域名: $yuming"
		rm -rf -- "/home/web/html/$yuming" > /dev/null 2>&1
		rm -f -- "/home/web/conf.d/$yuming.conf" > /dev/null 2>&1
		rm -f -- "/home/web/certs/${yuming}_key.pem" > /dev/null 2>&1
		rm -f -- "/home/web/certs/${yuming}_cert.pem" > /dev/null 2>&1
		rm -f -- "/home/web/certs/${yuming}.custom" > /dev/null 2>&1
		rm -f -- "/home/web/certs/${yuming}.auto-renewal" > /dev/null 2>&1

		# 将域名转换为数据库名
		dbname=$(echo "$yuming" | sed -e 's/[^A-Za-z0-9]/_/g')
		if [ -f /home/web/docker-compose.yml ] &&
			docker inspect mysql > /dev/null 2>&1; then
			dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
			echo "正在删除数据库: $dbname"
			if docker exec mysql mysql -u root -p"$dbrootpasswd" \
				-e "DROP DATABASE IF EXISTS \`${dbname}\`;" > /dev/null 2>&1; then
				echo "KPANEL_DELETE_DATABASE dropped $yuming"
			else
				echo "KPANEL_DELETE_DATABASE failed $yuming"
				action_status=1
			fi
		else
			echo "KPANEL_DELETE_DATABASE skipped $yuming"
		fi

		if [ -e "/home/web/html/$yuming" ] ||
			[ -e "/home/web/conf.d/$yuming.conf" ] ||
			[ -e "/home/web/certs/${yuming}_key.pem" ] ||
			[ -e "/home/web/certs/${yuming}_cert.pem" ]; then
			echo "站点产物删除不完整: $yuming"
			action_status=1
		else
			echo "KPANEL_DELETE_SITE deleted $yuming"
		fi
	done

	if docker inspect nginx > /dev/null 2>&1; then
		if ! docker exec nginx nginx -t > /dev/null 2>&1 ||
			! docker exec nginx nginx -s reload; then
			echo "Nginx 配置验证或重载失败"
			action_status=1
		fi
	else
		echo "KPANEL_DELETE_WARNING nginx_unavailable"
	fi

	return "$action_status"
}

nginx_reload() {
	if [ -f /home/web/config/waf/policy.json ]; then
		shared_waf_refresh
	else
		docker exec nginx nginx -t && docker exec nginx nginx -s reload
	fi
}

check_cf_mode() {
	CFmessage=""
	[ -f /home/web/config/waf/ban-cf.json ] || {
		[ ! -f /etc/fail2ban/action.d/cloudflare-docker.conf ] || CFmessage=" CF旧配置待迁移"
		return 0
	}
	local state
	shared_waf_cached || { CFmessage=" CF状态异常"; return 0; }
	state=$(shared_waf ban-status 2>/dev/null) || { CFmessage=" CF状态异常"; return 0; }
	CFmessage=$(printf '%s' "$state" | "$WAF_PYTHON" -I -X utf8 -c 'import json,sys; s=json.load(sys.stdin); print(" CF关闭清理待重试" if s.get("cleanupPending") else (" CF同步待核验" if not s["healthy"] else " CF等待同步" if s["pending"] else " CF模式已开启") if s["mode"]=="cloudflare" else " 源站封禁模式")')
}

web_cf_enable() {
	web_ban_install || return $?
	# Credentials travel over stdin, never through command arguments or logs.
	printf '%s\n%s\n' "$1" "$2" |
		"$WAF_PYTHON" -I -c 'import json,sys; print(json.dumps(dict(email=sys.stdin.readline().rstrip("\n"),key=sys.stdin.readline().rstrip("\n"))))' |
		shared_waf cf-on
}

nginx_http_on() {
	if kpanel_web_http_mode; then
		kpanel_web_http_config || exit 1
		kpanel_web_apply_created_access || return 1
		kpanel_web_confirm_created_access || return 1
		return 0
	fi

local ipv4_pattern='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
local ipv6_pattern='^(([0-9a-fA-F]{1,4}:){7,7}[0-9a-fA-F]{1,4}|([0-9a-fA-F]{1,4}:){1,7}:|([0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}|([0-9a-fA-F]{1,4}:){1,5}(:[0-9a-fA-F]{1,4}){1,2}|([0-9a-fA-F]{1,4}:){1,4}(:[0-9a-fA-F]{1,4}){1,3}|([0-9a-fA-F]{1,4}:){1,3}(:[0-9a-fA-F]{1,4}){1,4}|([0-9a-fA-F]{1,4}:){1,2}(:[0-9a-fA-F]{1,4}){1,5}|[0-9a-fA-F]{1,4}:((:[0-9a-fA-F]{1,4}){1,6})|:((:[0-9a-fA-F]{1,4}){1,7}|:)|fe80:(:[0-9a-fA-F]{0,4}){0,4}%[0-9a-zA-Z]{1,}|::(ffff(:0{1,4}){0,1}:){0,1}((25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?))|([0-9a-fA-F]{1,4}:){1,4}:((25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?))|([0-9a-fA-F]{1,4}:){1,4}:((25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?))|([0-9a-fA-F]{1,4}:){1,4}:((25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(25[0-5]|(2[0-4][0-9]|[01]?[0-9][0-9]?))))$'
if [[ ($yuming =~ $ipv4_pattern || $yuming =~ $ipv6_pattern) ]]; then
	sed -i '/if (\$scheme = http) {/,/}/s/^/#/' "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/${yuming}.conf}"
fi
	kpanel_web_apply_created_access || return 1
	kpanel_web_confirm_created_access || return 1

}

patch_wp_optimization() {
	local memory_limit="${1:-256M}" file work candidate
	[ -d "$ldnmp_web_root_base" ] || return 0
	while IFS= read -r -d '' file; do
		grep -Fq 'Happy publishing' "$file" || continue
		work=$(mktemp -d -- "${file%/*}/.kejilion-wp.XXXXXX") || return 1
		candidate="$work/config"
		# Keep credentials private and preserve access for PHP workers.
		if ! cp -p -- "$file" "$candidate" ||
			! awk -v limit="$memory_limit" '
				/^[[:space:]]*define[[:space:]]*\([[:space:]]*[\047"](WP_(MAX_)?MEMORY_LIMIT|WP_DEBUG(_DISPLAY|_LOG)?)[\047"]/ { next }
				/Happy publishing/ && !inserted {
					printf "define(\047WP_MEMORY_LIMIT\047, \047%s\047);\n", limit
					printf "define(\047WP_MAX_MEMORY_LIMIT\047, \047%s\047);\n", limit
					print "define(\047WP_DEBUG\047, false);"
					print "define(\047WP_DEBUG_DISPLAY\047, false);"
					print "define(\047WP_DEBUG_LOG\047, false);"
					inserted = 1
				}
				{ print }
			' "$file" > "$candidate" ||
			! mv -fT -- "$candidate" "$file"; then
			rm -f -- "$candidate"
			rmdir -- "$work"
			echo "无法更新 WordPress 配置: $file" >&2
			return 1
		fi
		rmdir -- "$work"
	done < <(find "$ldnmp_web_root_base" -type f -name wp-config.php -print0)
}

patch_wp_url() {
  local HOME_URL="$1"
  local SITE_URL="$2"
  local TARGET_DIR="/home/web/html"
  if kpanel_web_http_mode; then TARGET_DIR="/home/web/html/$yuming"; fi

  find "$TARGET_DIR" -type f -name "wp-config-sample.php" | while read -r FILE; do
	# 删除旧定义
	sed -i "/define(['\"]WP_HOME['\"].*/d" "$FILE"
	sed -i "/define(['\"]WP_SITEURL['\"].*/d" "$FILE"

	# 生成插入内容
	INSERT="
define('WP_HOME', '$HOME_URL');
define('WP_SITEURL', '$SITE_URL');
"

	# 插入到 “Happy publishing” 之前
	awk -v insert="$INSERT" '
	  /Happy publishing/ {
		print insert
	  }
	  { print }
	' "$FILE" > "$FILE.tmp" && mv -f "$FILE.tmp" "$FILE"

	echo "[+] Updated WP_HOME and WP_SITEURL in $FILE"
  done
}

nginx_template_install() {
	(
	set -euo pipefail
	local revision='bdb8cc42fb123b09b02dc5940d2596354efebb87'
	local expected_sha='c1d5d9706c9f1965c1af3664979cf54e0c9173b9b1c3924aeea49da228347d22'
	local target=/home/web/nginx.conf download backup='' url size actual_sha
	local gh_prefix="${gh_proxy:-https://}"
	[ -d /home/web ] && [ ! -L /home/web ] || { echo "Nginx 配置目录无效" >&2; exit 1; }
	if [ -e "$target" ] || [ -L "$target" ]; then
		[ -f "$target" ] && [ ! -L "$target" ] || { echo "Nginx 配置文件类型无效" >&2; exit 1; }
		# Existing WAF/custom configuration is migrated by the updater, never reset here.
        [ ! -s "$target" ] || exit 0
	fi
	download=$(mktemp /home/web/.nginx10.conf.download.XXXXXX) || exit 1
	trap 'rm -f -- "$download" ${backup:+"$backup"}' EXIT
	url="${gh_prefix}raw.githubusercontent.com/kejilion/nginx/${revision}/nginx10.conf"
	curl --fail --location --silent --show-error --connect-timeout 10 --max-time 45 --output "$download" "$url" || {
		echo "Nginx 配置模板下载失败" >&2; exit 1;
	}
	size=$(wc -c < "$download")
	[[ "$size" =~ ^[0-9]+$ ]] && [ "$size" -le 2097152 ] || { echo "Nginx 配置模板大小异常" >&2; exit 1; }
	actual_sha=$(sha256sum -- "$download" | awk '{print $1}')
	[ "$actual_sha" = "$expected_sha" ] || { echo "Nginx 配置模板摘要校验失败" >&2; exit 1; }
	if [ -e "$target" ]; then
		backup=$(mktemp /home/web/.nginx10.conf.backup.XXXXXX) || exit 1
		cp -p -- "$target" "$backup" || exit 1
		if ! cat -- "$download" > "$target"; then
			cat -- "$backup" > "$target" || { echo "Nginx 配置恢复失败" >&2; exit 86; }
			echo "Nginx 配置写入失败，已恢复原文件" >&2; exit 1
		fi
	else
		command install -m 0644 -- "$download" "$target" || exit 1
	fi
	)
}

nginx_br() {

	local mode=$1

	if ! grep -q "kjlion/nginx:alpine" /home/web/docker-compose.yml; then
		nginx_template_install || return $?
	fi

	if [ "$mode" == "on" ]; then
		# 开启 Brotli：去掉注释
		sed -i 's|# load_module /etc/nginx/modules/ngx_http_brotli_filter_module.so;|load_module /etc/nginx/modules/ngx_http_brotli_filter_module.so;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|# load_module /etc/nginx/modules/ngx_http_brotli_static_module.so;|load_module /etc/nginx/modules/ngx_http_brotli_static_module.so;|' /home/web/nginx.conf > /dev/null 2>&1

		sed -i 's|^\(\s*\)# brotli on;|\1brotli on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_static on;|\1brotli_static on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_comp_level \(.*\);|\1brotli_comp_level \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_buffers \(.*\);|\1brotli_buffers \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_min_length \(.*\);|\1brotli_min_length \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_window \(.*\);|\1brotli_window \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# brotli_types \(.*\);|\1brotli_types \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i '/brotli_types/,+6 s/^\(\s*\)#\s*/\1/' /home/web/nginx.conf

	elif [ "$mode" == "off" ]; then
		# 关闭 Brotli：加上注释
		sed -i 's|^load_module /etc/nginx/modules/ngx_http_brotli_filter_module.so;|# load_module /etc/nginx/modules/ngx_http_brotli_filter_module.so;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^load_module /etc/nginx/modules/ngx_http_brotli_static_module.so;|# load_module /etc/nginx/modules/ngx_http_brotli_static_module.so;|' /home/web/nginx.conf > /dev/null 2>&1

		sed -i 's|^\(\s*\)brotli on;|\1# brotli on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_static on;|\1# brotli_static on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_comp_level \(.*\);|\1# brotli_comp_level \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_buffers \(.*\);|\1# brotli_buffers \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_min_length \(.*\);|\1# brotli_min_length \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_window \(.*\);|\1# brotli_window \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)brotli_types \(.*\);|\1# brotli_types \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i '/brotli_types/,+6 {
			/^[[:space:]]*[^#[:space:]]/ s/^\(\s*\)/\1# /
		}' /home/web/nginx.conf

	else
		echo "无效的参数：使用 'on' 或 'off'"
		return 1
	fi

	# 检查 nginx 镜像并根据情况处理
	if grep -q "kjlion/nginx:alpine" /home/web/docker-compose.yml; then
		nginx_reload
	else
		sed -i 's|nginx:alpine|kjlion/nginx:alpine|g' /home/web/docker-compose.yml
		nginx_upgrade
	fi


}

nginx_zstd() {

	local mode=$1

	if ! grep -q "kjlion/nginx:alpine" /home/web/docker-compose.yml; then
		nginx_template_install || return $?
	fi

	if [ "$mode" == "on" ]; then
		# 开启 Zstd：去掉注释
		sed -i 's|# load_module /etc/nginx/modules/ngx_http_zstd_filter_module.so;|load_module /etc/nginx/modules/ngx_http_zstd_filter_module.so;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|# load_module /etc/nginx/modules/ngx_http_zstd_static_module.so;|load_module /etc/nginx/modules/ngx_http_zstd_static_module.so;|' /home/web/nginx.conf > /dev/null 2>&1

		sed -i 's|^\(\s*\)# zstd on;|\1zstd on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# zstd_static on;|\1zstd_static on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# zstd_comp_level \(.*\);|\1zstd_comp_level \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# zstd_buffers \(.*\);|\1zstd_buffers \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# zstd_min_length \(.*\);|\1zstd_min_length \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)# zstd_types \(.*\);|\1zstd_types \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i '/zstd_types/,+6 s/^\(\s*\)#\s*/\1/' /home/web/nginx.conf



	elif [ "$mode" == "off" ]; then
		# 关闭 Zstd：加上注释
		sed -i 's|^load_module /etc/nginx/modules/ngx_http_zstd_filter_module.so;|# load_module /etc/nginx/modules/ngx_http_zstd_filter_module.so;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^load_module /etc/nginx/modules/ngx_http_zstd_static_module.so;|# load_module /etc/nginx/modules/ngx_http_zstd_static_module.so;|' /home/web/nginx.conf > /dev/null 2>&1

		sed -i 's|^\(\s*\)zstd on;|\1# zstd on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)zstd_static on;|\1# zstd_static on;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)zstd_comp_level \(.*\);|\1# zstd_comp_level \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)zstd_buffers \(.*\);|\1# zstd_buffers \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)zstd_min_length \(.*\);|\1# zstd_min_length \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i 's|^\(\s*\)zstd_types \(.*\);|\1# zstd_types \2;|' /home/web/nginx.conf > /dev/null 2>&1
		sed -i '/zstd_types/,+6 {
			/^[[:space:]]*[^#[:space:]]/ s/^\(\s*\)/\1# /
		}' /home/web/nginx.conf


	else
		echo "无效的参数：使用 'on' 或 'off'"
		return 1
	fi

	# 检查 nginx 镜像并根据情况处理
	if grep -q "kjlion/nginx:alpine" /home/web/docker-compose.yml; then
		nginx_reload
	else
		sed -i 's|nginx:alpine|kjlion/nginx:alpine|g' /home/web/docker-compose.yml
		nginx_upgrade
	fi



}

nginx_gzip() {

	local mode=$1
	if [ "$mode" == "on" ]; then
		sed -i 's|^\(\s*\)# gzip on;|\1gzip on;|' /home/web/nginx.conf > /dev/null 2>&1
	elif [ "$mode" == "off" ]; then
		sed -i 's|^\(\s*\)gzip on;|\1# gzip on;|' /home/web/nginx.conf > /dev/null 2>&1
	else
		echo "无效的参数：使用 'on' 或 'off'"
		return 1
	fi

	docker exec nginx nginx -s reload

}

web_security() {
	  send_stats "LDNMP环境防御"
	  while true; do
		check_f2b_status
		check_waf_status
		check_cf_mode
			  clear
			  echo -e "服务器网站防御程序 ${check_f2b_status}${gl_lv}${CFmessage}${waf_status}${gl_bai}"
			  echo "------------------------"
			  echo "1. 安装防御程序"
			  echo "------------------------"
			  echo "5. 查看SSH拦截记录                6. 查看网站拦截记录"
			  echo "7. 查看防御规则列表               8. 查看日志实时监控"
			  echo "------------------------"
			  echo "11. 配置拦截参数                  12. 清除所有拉黑的IP"
			  echo "------------------------"
			  echo "21. 开启CF封禁模式                22. 高负载开启5秒盾"
			  echo "------------------------"
			  echo "23. 关闭CF封禁模式（保留源站防护）"
			  echo "24. 关闭高负载5秒盾"
			  echo "31. 开启WAF                       32. 关闭WAF"
			  echo "33. 开启DDOS防御                  34. 关闭DDOS防御"
			  echo "------------------------"
			  echo "9. 卸载防御程序"
			  echo "------------------------"
			  echo "0. 返回上一级选单"
			  echo "------------------------"
			  read -e -p "请输入你的选择: " sub_choice
			  case $sub_choice in
				  1)
					  web_ban_install || { echo "防护链路配置失败" >&2; continue; }
					  ;;
				  5)
					  echo "------------------------"
					  f2b_sshd
					  echo "------------------------"
					  ;;
				  6)
					  if command -v fail2ban-client >/dev/null 2>&1 && fail2ban-client ping >/dev/null 2>&1 &&
							  jail_overview=$(fail2ban-client status 2>/dev/null); then
						  jail_list=$(printf '%s\n' "$jail_overview" | sed -n 's/^.*Jail list:[[:space:]]*//p' | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
						  for jail in waf-attack waf-rate; do
							  if printf '%s\n' "$jail_list" | grep -Fxq -- "$jail" && jail_status=$(fail2ban-client status "$jail" 2>/dev/null); then
								  printf '%s\n' "$jail_status"
							  else
								  echo "网站 Jail $jail 未安装或未加载，请选择 1 安装防御程序后重试。"
							  fi
						  done
						  if printf '%s\n' "$jail_list" | grep -Fxq -- waf-api-invalid && jail_status=$(fail2ban-client status waf-api-invalid 2>/dev/null); then
							  printf '%s\n' "$jail_status"
						  fi
					  else
						  echo "Fail2Ban 未运行，无法读取网站拦截记录。"
					  fi
					  shared_waf ban-status || echo "WAF/CF 状态读取失败，请检查缓存和配置。" >&2
					  ;;
				  7)
					  fail2ban-client status
					  ;;
				  8)
					  tail -f /var/log/fail2ban.log

					  ;;
				  9)
					  web_ban_remove || { echo "封禁清理未完成，停止卸载" >&2; continue; }
					  remove fail2ban
					  rm -rf /etc/fail2ban
					  crontab -l | grep -v "CF-Under-Attack.sh" | crontab - 2>/dev/null
					  echo "Fail2Ban防御程序已卸载"
					  break
					  ;;

				  11)
					  install nano
					  echo "调整 waf-attack / waf-rate 的 maxretry、findtime、bantime（首次封禁秒数）；不修改过滤器和动作。"
					  echo "默认递进：10分钟、1小时、6小时、24小时；实际时间以各规则配置为准。"
					  echo "bantime.increment=false 可关闭该规则递进；历史保留时间由 Fail2Ban 数据库配置决定。"
					  nano /etc/fail2ban/jail.d/zz-waf-managed.local
					  fail2ban-client -t || { echo "配置检查失败" >&2; continue; }
					  shared_waf ban-install || { echo "防护参数未完整应用，请检查上方错误并修正配置。" >&2; continue; }
					  fail2ban-client status
					  break
					  ;;

				  12)
					  web_ban_clear || continue
					  ;;

				  21)
					  echo "使用邮箱和 Global API Key；API Token 用户邮箱留空，需要 Zone Read / Zone WAF Edit。"
					  echo "按域名同步封禁，不再创建账号级 IP 黑名单。"
					  read -r -p "输入CF邮箱（Token留空）: " cfuser
					  read -r -s -p "输入CF Key或Token: " cftoken; echo
					  if web_cf_enable "$cfuser" "$cftoken"; then
						  echo "CF封禁模式已配置，事件按分钟同步，源站封禁持续有效"
					  else
						  echo "CF同步未完成，请检查 k web waf ban-status" >&2
					  fi
					  unset cfuser cftoken
					  ;;
				  23)
					  shared_waf cf-off || { echo "CF规则清理未完成，凭据已保留供重试" >&2; continue; }
					  ;;
				  24)
					  kpanel_ldnmp_cloudflare_shield_off || { echo "高负载5秒盾关闭失败，请检查定时任务" >&2; continue; }
					  echo "高负载5秒盾已关闭，CF封禁模式与源站防护保持不变"
					  ;;
				  22)
					  send_stats "高负载开启5秒盾"
					  echo -e "${gl_huang}网站每5分钟自动检测，当达检测到高负载会自动开盾，低负载也会自动关闭5秒盾。${gl_bai}"
					  echo "--------------"
					  echo "获取CF参数: "
					  echo -e "到cf后台右上角我的个人资料，选择左侧API令牌，获取${gl_huang}Global API Key${gl_bai}"
					  echo -e "到cf后台域名概要页面右下方获取${gl_huang}区域ID${gl_bai}"
					  echo "https://dash.cloudflare.com/login"
					  echo "--------------"
					  read -e -p "输入CF的账号: " cfuser
					  read -e -p "输入CF的Global API Key: " cftoken
					  read -e -p "输入CF中域名的区域ID: " cfzonID

					  cd ~
					  install jq bc
					  check_crontab_installed
					  if ! cf_shield_install_script "$cfuser" "$cftoken" "$cfzonID"; then
						  unset cfuser cftoken cfzonID
						  continue
					  fi

					  local cron_job="*/5 * * * * /root/CF-Under-Attack.sh"

					  local existing_cron
					  existing_cron=$(crontab -l 2>/dev/null | grep -F "CF-Under-Attack.sh" || true)

					  if [ -z "$existing_cron" ]; then
						  (crontab -l 2>/dev/null; echo "$cron_job") | crontab -
						  echo "高负载自动开盾脚本已添加"
					  else
						  echo "自动开盾脚本已存在，无需添加"
					  fi
					  unset cfuser cftoken cfzonID

					  ;;

				  31)
					  if nginx_waf on; then
						  echo "站点WAF已开启"
						  send_stats "站点WAF已开启"
					  else
						  echo "WAF 开启失败，请检查以上错误与恢复点" >&2
						  read -r -n 1 -s -p "按任意键继续..."
						  continue
					  fi
					  ;;

				  32)
					  if nginx_waf off; then
						  echo "站点WAF已关闭"
						  send_stats "站点WAF已关闭"
					  else
						  echo "WAF 关闭失败，请检查以上错误与恢复点" >&2
						  read -r -n 1 -s -p "按任意键继续..."
						  continue
					  fi
					  ;;

				  33)
					  enable_ddos_defense
					  ;;

				  34)
					  disable_ddos_defense
					  ;;

				  *)
					  break
					  ;;
			  esac
	  break_end
	  done
}

check_ldnmp_mode() {

	local MYSQL_CONTAINER="mysql"
	local MYSQL_CONF="/etc/mysql/conf.d/custom_mysql_config.cnf"

	# 检查 MySQL 配置文件中是否包含 4096M
	if docker exec "$MYSQL_CONTAINER" grep -q "4096M" "$MYSQL_CONF" 2>/dev/null; then
		mode_info=" 高性能模式"
	else
		mode_info=" 标准模式"
	fi



}

check_nginx_compression() {

	local CONFIG_FILE="/home/web/nginx.conf"

	# 检查 zstd 是否开启且未被注释（整行以 zstd on; 开头）
	if grep -qE '^\s*zstd\s+on;' "$CONFIG_FILE"; then
		zstd_status=" zstd压缩已开启"
	else
		zstd_status=""
	fi

	# 检查 brotli 是否开启且未被注释
	if grep -qE '^\s*brotli\s+on;' "$CONFIG_FILE"; then
		br_status=" br压缩已开启"
	else
		br_status=""
	fi

	# 检查 gzip 是否开启且未被注释
	if grep -qE '^\s*gzip\s+on;' "$CONFIG_FILE"; then
		gzip_status=" gzip压缩已开启"
	else
		gzip_status=""
	fi
}

ldnmp_optimization_mode() {
	local mode="${1:-}"
	local cpu_cores connections connections_per_core php_fpm_source mysql_source
	case "$mode" in
		standard)
			connections_per_core=1024
			php_fpm_source="www-1.conf"
			mysql_source="custom_mysql_config-1.cnf"
			;;
		high)
			connections_per_core=2048
			php_fpm_source="www.conf"
			mysql_source="custom_mysql_config.cnf"
			;;
		*)
			echo "不支持的 LDNMP 优化模式" >&2
			return 2
			;;
	esac

	cpu_cores=$(nproc)
	connections=$((connections_per_core * cpu_cores))
	sed -i "s/worker_processes.*/worker_processes ${cpu_cores};/" /home/web/nginx.conf
	sed -i "s/worker_connections.*/worker_connections ${connections};/" /home/web/nginx.conf

	wget -O /home/optimized_php.ini "${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/optimized_php.ini" &&
		docker cp /home/optimized_php.ini php:/usr/local/etc/php/conf.d/optimized_php.ini
	docker inspect php74 >/dev/null 2>&1 &&
		docker cp /home/optimized_php.ini php74:/usr/local/etc/php/conf.d/optimized_php.ini
	rm -f /home/optimized_php.ini

	wget -O /home/www.conf "${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/${php_fpm_source}" &&
		docker cp /home/www.conf php:/usr/local/etc/php-fpm.d/www.conf
	docker inspect php74 >/dev/null 2>&1 &&
		docker cp /home/www.conf php74:/usr/local/etc/php-fpm.d/www.conf
	rm -f /home/www.conf

	if [ "$mode" = high ]; then
		patch_wp_optimization 512M || return 1
	else
		patch_wp_optimization || return 1
	fi
	fix_phpfpm_conf php
	docker inspect php74 >/dev/null 2>&1 && fix_phpfpm_conf php74

	wget -O /home/custom_mysql_config.cnf \
		"${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/${mysql_source}" &&
		docker cp /home/custom_mysql_config.cnf mysql:/etc/mysql/conf.d/
	rm -f /home/custom_mysql_config.cnf

	cd /home/web && docker compose restart || return 1
	if [ "$mode" = high ]; then
		optimize_web_server
		echo "LDNMP环境已设置成 高性能模式"
	else
		optimize_balanced
		echo "LDNMP环境已设置成 标准模式"
	fi
}

web_optimization() {
		  while true; do
		  	  check_ldnmp_mode
			  check_nginx_compression
			  clear
			  send_stats "优化LDNMP环境"
			  echo -e "优化LDNMP环境${gl_lv}${mode_info}${gzip_status}${br_status}${zstd_status}${gl_bai}"
			  echo "------------------------"
			  echo "1. 标准模式              2. 高性能模式 (推荐2H4G以上)"
			  echo "------------------------"
			  echo "3. 开启gzip压缩          4. 关闭gzip压缩"
			  echo "5. 开启br压缩            6. 关闭br压缩"
			  echo "7. 开启zstd压缩          8. 关闭zstd压缩"
			  echo "------------------------"
			  echo "0. 返回上一级选单"
			  echo "------------------------"
			  read -e -p "请输入你的选择: " sub_choice
			  case $sub_choice in
				  1)
				  send_stats "站点标准模式"
				  ldnmp_optimization_mode standard
					  ;;
				  2)
				  send_stats "站点高性能模式"
				  ldnmp_optimization_mode high
					  ;;
				  3)
				  send_stats "nginx_gzip on"
				  nginx_gzip on
					  ;;
				  4)
				  send_stats "nginx_gzip off"
				  nginx_gzip off
					  ;;
				  5)
				  send_stats "nginx_br on"
				  nginx_br on
					  ;;
				  6)
				  send_stats "nginx_br off"
				  nginx_br off
					  ;;
				  7)
				  send_stats "nginx_zstd on"
				  nginx_zstd on
					  ;;
				  8)
				  send_stats "nginx_zstd off"
				  nginx_zstd off
					  ;;
				  *)
					  break
					  ;;
			  esac
			  break_end

		  done


}

kpanel_web_progress() {
	[ "${KJ_WEB_NONINTERACTIVE:-}" = "1" ] || return 0
	printf 'KPANEL_PROGRESS %s %s\n' "$1" "$2"
}

kpanel_web_interactive() {
	[ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ] &&
		[ "${KJ_WEB_INTERACTIVE:-0}" = "1" ]
}

ldnmp_install_status_one() {

   if docker inspect "php" &>/dev/null; then
	clear
	send_stats "无法再次安装LDNMP环境"
	echo -e "${gl_huang}提示: ${gl_bai}建站环境已安装。无需再次安装！"
	break_end
	linux_ldnmp
   fi

}

ldnmp_install_all() {
cd ~
send_stats "安装LDNMP环境"
root_use
clear
echo -e "${gl_huang}LDNMP环境未安装，开始安装LDNMP环境...${gl_bai}"
check_disk_space 3 /home
install_dependency || return $?
install_docker || return $?
install_certbot || return $?
nginx_install_update_dependencies || return $?
install_ldnmp_conf || return $?
install_ldnmp

}

nginx_install_all() {
local existing_config=false
if docker inspect nginx >/dev/null 2>&1; then
  echo "Nginx 容器已存在，正在检查运行状态。"
  nginx_wait_ready || { echo "现有 Nginx 未就绪，请检查容器和配置后重试。" >&2; return 1; }
  return 0
fi
[ ! -s /home/web/docker-compose.yml ] || existing_config=true
cd ~
send_stats "安装nginx环境"
root_use
clear
echo -e "${gl_huang}nginx未安装，开始安装nginx环境...${gl_bai}"
install_dependency || return $?
install_docker || return $?
install_certbot || return $?
nginx_install_update_dependencies || return $?
install_ldnmp_conf || return $?
nginx_upgrade || return $?
# First-install housekeeping stays here; routine updates preserve existing jobs
# and website ownership instead of reapplying installation defaults.
(crontab -l 2>/dev/null | grep -Fvx '0 2 * * * docker exec nginx apk add logrotate && docker exec nginx logrotate -f /etc/logrotate.conf';
 printf '%s\n' '0 2 * * * docker exec nginx apk add logrotate && docker exec nginx logrotate -f /etc/logrotate.conf') | crontab - || return 1
if [ "$existing_config" = false ]; then
  docker exec nginx chown -R nginx:nginx /var/www/html || return 1
fi
docker exec nginx mkdir -p /var/cache/nginx/proxy /var/cache/nginx/fastcgi || return 1
docker exec nginx chown -R nginx:nginx /var/cache/nginx/proxy /var/cache/nginx/fastcgi || return 1
clear
local nginx_version=$(docker exec nginx nginx -v 2>&1)
local nginx_version=$(echo "$nginx_version" | grep -oP "nginx/\K[0-9]+\.[0-9]+\.[0-9]+")
echo "nginx已安装完成"
echo -e "当前版本: ${gl_huang}v$nginx_version${gl_bai}"
echo ""

}

ldnmp_install_status() {

	if ! docker inspect "php" &>/dev/null; then
		send_stats "请先安装LDNMP环境"
		ldnmp_install_all
	fi

}

nginx_install_status() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system nginx_install_status "$@"; return $?
	fi

	if ! docker inspect "nginx" &>/dev/null; then
		send_stats "请先安装nginx环境"
		nginx_install_all
	fi

}

ldnmp_web_on() {
	  clear
	  echo "您的 $webname 搭建好了！"
	  if kpanel_web_http_mode; then echo "http://$yuming:$KJ_WEB_HTTP_PORT"; else echo "https://$yuming"; fi
	  echo "------------------------"
	  echo "$webname 安装信息如下: "

}

nginx_web_on() {
	kpanel_web_confirm_created_access || return 1
	if ! shared_waf_refresh; then
		kpanel_web_confirm_created_access || true
		return 1
	fi
	kpanel_web_confirm_created_access || return 1
	if kpanel_web_http_mode; then
		echo "http://$yuming:$KJ_WEB_HTTP_PORT"
		return 0
	fi
	clear

	local ipv4_pattern='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
	local ipv6_pattern='^(([0-9A-Fa-f]{1,4}:){1,7}:|([0-9A-Fa-f]{1,4}:){7,7}[0-9A-Fa-f]{1,4}|::1)$'

	echo "您的 $webname 搭建好了！"

	if [[ "$yuming" =~ $ipv4_pattern || "$yuming" =~ $ipv6_pattern ]]; then
		mv /home/web/conf.d/"$yuming".conf /home/web/conf.d/"${yuming}_${access_port}".conf || return 1
		if [[ "$yuming" == *:* ]]; then
			echo "https://[$yuming]:$access_port"
		else
			echo "https://$yuming:$access_port"
		fi
		echo "如使用自签名证书，浏览器会提示证书不受信任，需手动确认或导入信任。"
	elif grep -q '^[[:space:]]*#.*if (\$scheme = http)' "/home/web/conf.d/"$yuming".conf"; then
		echo "http://$yuming"
	else
		echo "https://$yuming"
	fi
}

ldnmp_wp() {
  clear
  # wordpress
  webname="WordPress"
  yuming="${1:-}"
  kpanel_web_progress 10 "正在校验 WordPress 域名与现有站点"
  send_stats "安装$webname"
  echo "开始部署 $webname"
  if [ -z "$yuming" ]; then
	add_yuming
  fi
  repeat_add_yuming
  kpanel_web_progress 20 "正在准备 kejilion.sh LDNMP 环境"
  ldnmp_install_status


  kpanel_web_progress 35 "正在签发并配置站点证书"
  install_ssltls
  certs_status
  kpanel_web_progress 50 "正在创建 WordPress 数据库与账号"
  add_db

  kpanel_web_progress 60 "正在获取 kejilion.sh WordPress Nginx 配置"
  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
  kpanel_web_prepare_config || return 1
  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/wordpress.com.conf
  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
  nginx_http_on || return 1


  kpanel_web_progress 75 "正在获取并配置 kejilion.sh WordPress 源码"
  cd /home/web/html
  prepare_ldnmp_site_root "$yuming" || return 1
  cd $yuming
  wget -O latest.zip ${gh_proxy}github.com/kejilion/Website_source_code/raw/refs/heads/main/wp-latest.zip
  unzip latest.zip
  rm latest.zip
  echo "define('FS_METHOD', 'direct'); define('WP_REDIS_HOST', 'redis'); define('WP_REDIS_PORT', '6379'); define('WP_REDIS_MAXTTL', 86400); define('WP_CACHE_KEY_SALT', '${yuming}_');" >> /home/web/html/$yuming/wordpress/wp-config-sample.php
  sed -i "s|database_name_here|$dbname|g" /home/web/html/$yuming/wordpress/wp-config-sample.php
  sed -i "s|username_here|$dbuse|g" /home/web/html/$yuming/wordpress/wp-config-sample.php
  sed -i "s|password_here|$dbusepasswd|g" /home/web/html/$yuming/wordpress/wp-config-sample.php
  sed -i "s|localhost|mysql|g" /home/web/html/$yuming/wordpress/wp-config-sample.php
  if kpanel_web_http_mode; then
    patch_wp_url "http://$yuming:$KJ_WEB_HTTP_PORT" "http://$yuming:$KJ_WEB_HTTP_PORT"
  else
    patch_wp_url "https://$yuming" "https://$yuming"
  fi
  cp /home/web/html/$yuming/wordpress/wp-config-sample.php /home/web/html/$yuming/wordpress/wp-config.php


  kpanel_web_progress 90 "正在重启 LDNMP 并核验 WordPress 站点"
  normalize_ldnmp_site_permissions "$yuming" || return 1
  chmod 0640 "/home/web/html/$yuming/wordpress/wp-config.php" || return 1
  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }
  kpanel_web_confirm_created_access || return 1
  nginx_web_on

}

ldnmp_Proxy() {
	clear
	webname="反向代理-IP+端口"
	yuming="${1:-}"
	reverseproxy="${2:-}"
	port="${3:-}"

	kpanel_web_progress 10 "正在校验反向代理域名与上游地址"
	send_stats "安装$webname"
	echo "开始部署 $webname"
	if [ -z "$yuming" ]; then
		add_yuming
	fi

	check_ip_and_get_access_port "$yuming" || return $?

	if [ -z "$reverseproxy" ]; then
		read -e -p "请输入你的反代IP (回车默认本机IP 127.0.0.1): " reverseproxy
		reverseproxy=${reverseproxy:-127.0.0.1}
	fi

	if [ -z "$port" ]; then
		read -e -p "请输入你的反代端口: " port
	fi
	kpanel_web_progress 25 "正在准备 kejilion.sh Nginx 环境"
	nginx_install_status || return $?


	kpanel_web_progress 40 "正在签发并配置反向代理证书"
	install_ssltls
	certs_status || return $?

	kpanel_app_write_proxy
}

kpanel_app_write_proxy() {
	if [ "${KJ_APP_CONCURRENCY:-}" = "1" ] && ! kpanel_app_lock_held system; then
		kpanel_app_with_lock system kpanel_app_write_proxy "$@"; return $?
	fi
	kpanel_web_progress 60 "正在获取 kejilion.sh 反向代理配置"
	wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf || return $?
	kpanel_web_prepare_config || return 1
	wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/reverse-proxy-backend.conf || return $?

	backend=$(tr -dc 'A-Za-z' < /dev/urandom | head -c 8)
	sed -i "s/backend_yuming_com/backend_$backend/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return $?


	sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return $?

	reverseproxy_port="$reverseproxy:$port"
	upstream_servers=""
	for server in $reverseproxy_port; do
		upstream_servers="$upstream_servers    server $server;\n"
	done

	sed -i "s/# 动态添加/$upstream_servers/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return $?
	sed -i '/remote_addr/d' "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return $?

	update_nginx_listen_port "$yuming" "$access_port" || return $?

	kpanel_web_progress 85 "正在校验并重载反向代理配置"
	nginx_http_on || return $?
	kpanel_web_reload_site || return $?
	nginx_web_on
}

kpanel_proxy_cli() {
	ldnmp_Proxy "$@" || return $?
	if [ "${KJ_WEB_PROXY_KEEP_DIRECT:-0}" = 1 ]; then return 0; fi
	find_container_by_host_port "$port"
	if [ -z "$docker_name" ]; then
		close_port "$port" || return $?
		echo "已阻止IP+端口访问该服务"
	else
		ip_address
		close_port "$port" || return $?
		block_container_port "$docker_name" "$ipv4_address" || return $?
	fi
}

ldnmp_Proxy_backend() {
	clear
	webname="反向代理-负载均衡"

	send_stats "安装$webname"
	echo "开始部署 $webname"
	if [ -z "$yuming" ]; then
		add_yuming
	fi

	check_ip_and_get_access_port "$yuming" || return $?

	if [ -z "$reverseproxy_port" ]; then
		read -e -p "请输入你的多个反代IP+端口用空格隔开（例如 127.0.0.1:3000 127.0.0.1:3002）： " reverseproxy_port
	fi

	nginx_install_status

	install_ssltls
	certs_status

	wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	kpanel_web_prepare_config || return 1
	wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/reverse-proxy-backend.conf

	backend=$(tr -dc 'A-Za-z' < /dev/urandom | head -c 8)
	sed -i "s/backend_yuming_com/backend_$backend/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"


	sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	upstream_servers=""
	for server in $reverseproxy_port; do
		upstream_servers="$upstream_servers    server $server;\n"
	done

	sed -i "s/# 动态添加/$upstream_servers/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"


	update_nginx_listen_port "$yuming" "$access_port" || return $?

	nginx_http_on || return 1
	kpanel_web_reload_site || return 1
	nginx_web_on
}

list_stream_services() {

	STREAM_DIR="/home/web/stream.d"
	printf "%-25s %-18s %-25s %-20s\n" "服务名" "通信类型" "本机地址" "后端地址"

	if [ -z "$(ls -A "$STREAM_DIR")" ]; then
		return
	fi

	for conf in "$STREAM_DIR"/*; do
		# 服务名取文件名
		service_name=$(basename "$conf" .conf)

		# 获取 upstream 块中的 server 后端 IP:端口
		backend=$(grep -Po '(?<=server )[^;]+' "$conf" | head -n1)

		# 获取 listen 端口
		listen_port=$(grep -Po '(?<=listen )[^;]+' "$conf" | head -n1)

		# 默认本地 IP
		ip_address
		local_ip="$ipv4_address"

		# 获取通信类型，优先从文件名后缀或内容判断
		if grep -qi 'udp;' "$conf"; then
			proto="udp"
		else
			proto="tcp"
		fi

		# 拼接监听 IP:端口
		local_addr="$local_ip:$listen_port"

		printf "%-22s %-14s %-21s %-20s\n" "$service_name" "$proto" "$local_addr" "$backend"
	done
}

stream_panel() {
	send_stats "Stream四层代理"
	local app_id="104"
	local docker_name="nginx"

	while true; do
		clear
		check_docker_app
		check_docker_image_update $docker_name
		echo -e "Stream四层代理转发工具 $check_docker $update_status"
		echo "NGINX Stream 是 NGINX 的 TCP/UDP 代理模块，用于实现高性能的 传输层流量转发和负载均衡。"
		echo "------------------------"
		if [ -d "/home/web/stream.d" ]; then
			list_stream_services
		fi
		echo ""
		echo "------------------------"
		echo "1. 安装               2. 更新               3. 卸载"
		echo "------------------------"
		echo "4. 添加转发服务       5. 修改转发服务       6. 删除转发服务"
		echo "------------------------"
		echo "0. 返回上一级选单"
		echo "------------------------"
		read -e -p "输入你的选择: " choice
		case $choice in
			1)
				nginx_install_status
				add_app_id || return 1
				send_stats "安装Stream四层代理"
				;;
			2)
				update_docker_compose_with_db_creds
				nginx_upgrade
				add_app_id || return 1
				send_stats "更新Stream四层代理"
				;;
			3)
				read -e -p "确定要删除 nginx 容器吗？这可能会影响网站功能！(y/N): " confirm
				if [[ "$confirm" =~ ^[Yy]$ ]]; then
					docker rm -f nginx
					remove_app_id || return 1
					send_stats "更新Stream四层代理"
					echo "nginx 容器已删除。"
				else
					echo "操作已取消。"
				fi

				;;

			4)
				ldnmp_Proxy_backend_stream
				add_app_id || return 1
				send_stats "添加四层代理"
				;;
			5)
				send_stats "编辑转发配置"
				read -e -p "请输入你要编辑的服务名: " stream_name
				install nano
				nano /home/web/stream.d/$stream_name.conf
				docker restart nginx
				send_stats "修改四层代理"
				;;
			6)
				send_stats "删除转发配置"
				read -e -p "请输入你要删除的服务名: " stream_name
				rm /home/web/stream.d/$stream_name.conf > /dev/null 2>&1
				docker restart nginx
				send_stats "删除四层代理"
				;;
			*)
				break
				;;
		esac
		break_end
	done
}

ldnmp_Proxy_backend_stream() {
	clear
	webname="Stream四层代理-负载均衡"

	send_stats "安装$webname"
	echo "开始部署 $webname"

	# 获取代理名称
	read -erp "请输入代理转发名称 (如 mysql_proxy): " proxy_name
	if [ -z "$proxy_name" ]; then
		echo "名称不能为空"; return 1
	fi

	# 获取监听端口
	read -erp "请输入本机监听端口 (如 3306): " listen_port
	if ! [[ "$listen_port" =~ ^[0-9]+$ ]]; then
		echo "端口必须是数字"; return 1
	fi

	echo "请选择协议类型："
	echo "1. TCP    2. UDP"
	read -erp "请输入序号 [1-2]: " proto_choice

	case "$proto_choice" in
		1) proto="tcp"; listen_suffix="" ;;
		2) proto="udp"; listen_suffix=" udp" ;;
		*) echo "无效选择"; return 1 ;;
	esac

	read -e -p "请输入你的一个或者多个后端IP+端口用空格隔开（例如 10.13.0.2:3306 10.13.0.3:3306）： " reverseproxy_port

	nginx_install_status
	cd /home && mkdir -p web/stream.d
	grep -q '^[[:space:]]*stream[[:space:]]*{' /home/web/nginx.conf || echo -e '\nstream {\n    include /etc/nginx/stream.d/*.conf;\n}' | tee -a /home/web/nginx.conf
	wget -O /home/web/stream.d/$proxy_name.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/reverse-proxy-backend-stream.conf

	backend=$(tr -dc 'A-Za-z' < /dev/urandom | head -c 8)
	sed -i "s/backend_yuming_com/${proxy_name}_${backend}/g" /home/web/stream.d/"$proxy_name".conf
	sed -i "s|listen 80|listen $listen_port $listen_suffix|g" /home/web/stream.d/$proxy_name.conf
	sed -i "s|listen \[::\]:|listen [::]:${listen_port} ${listen_suffix}|g" "/home/web/stream.d/${proxy_name}.conf"

	upstream_servers=""
	for server in $reverseproxy_port; do
		upstream_servers="$upstream_servers    server $server;\n"
	done

	sed -i "s/# 动态添加/$upstream_servers/g" /home/web/stream.d/$proxy_name.conf

	docker exec nginx nginx -s reload
	clear
	echo "您的 $webname 搭建好了！"
	echo "------------------------"
	echo "访问地址:"
	ip_address
	if [ -n "$ipv4_address" ]; then
		echo "$ipv4_address:${listen_port}"
	fi
	if [ -n "$ipv6_address" ]; then
		echo "$ipv6_address:${listen_port}"
	fi
	echo ""
}

ldnmp_site_config_files() {
	local conf
	for conf in /home/web/conf.d/*.conf; do
		[ -f "$conf" ] || continue
		case "${conf##*/}" in default.conf|map.conf) continue ;; esac
		printf '%s\n' "$conf"
	done
}

ldnmp_site_count() {
	ldnmp_site_config_files | awk 'END { print NR+0 }'
}

ldnmp_site_config_endpoints() {
	LC_ALL=C awk '
	function flush() {
		if (length(word)) { words[++nw]=word; word="" }
	}
	function host_valid(host) {
		return host ~ /^[A-Za-z0-9][A-Za-z0-9.-]*$/ ||
			(host ~ /^[0-9A-Fa-f:]+$/ && index(host, ":"))
	}
	function directive(    i, value) {
		if (sid && depth==server_depth) {
			if (words[1]=="server_name" && !names[sid]) {
				for (i=2; i<=nw; i++) if (host_valid(words[i])) { names[sid]=words[i]; break }
			} else if (words[1]=="listen") {
				value=""
				for (i=2; i<=nw; i++) value=value (i==2 ? "" : " ") words[i]
				listens[sid,++listen_count[sid]]=value
			} else if (words[1]=="ssl_certificate" && !cert[sid]) cert[sid]=words[2]
			else if (words[1]=="ssl") { has_ssl[sid]=1; legacy_ssl[sid]=(words[2]=="on") }
			else if (words[1]=="include") included[sid]=1
		} else if (depth==1 && blocks[depth]=="http") {
			if (words[1]=="ssl_certificate") http_cert=words[2]
			if (words[1]=="ssl") http_ssl=(words[2]=="on")
		}
	}
	function delimiter(ch) {
		flush()
		if (ch=="{") {
			if (nw==1 && words[1]=="server" && (depth==0 || (depth==1 && blocks[1]=="http"))) {
				sid=++servers; server_depth=depth+1
			}
			blocks[++depth]=words[1]
		} else if (ch=="}") {
			if (depth==server_depth) sid=0
			if (depth>0) depth--
		} else directive()
		nw=0
	}
	function emit(address, certificate,    key) {
		key=address SUBSEP certificate
		if (!seen[key]++) { print address "\t" certificate; emitted++ }
	}
	{
		line=$0 "\n"
		for (pos=1; pos<=length(line); pos++) {
			ch=substr(line,pos,1)
			if (comment) { if (ch=="\n") comment=0; continue }
			if (escaped) { word=word ch; escaped=0; continue }
			if (ch=="\\") { escaped=1; continue }
			if (quote!="") { if (ch==quote) quote=""; else word=word ch; continue }
			if (variable) { word=word ch; if (ch=="}") variable=0; continue }
			if (ch=="{" && substr(word,length(word),1)=="$") { word=word ch; variable=1; continue }
			if (ch=="\"" || ch==sprintf("%c",39)) { quote=ch; continue }
			if (ch=="#") { flush(); comment=1; continue }
			if (ch=="{" || ch=="}" || ch==";") { delimiter(ch); continue }
			if (ch ~ /[[:space:]]/) flush(); else word=word ch
		}
	}
	END {
		for (s=1; s<=servers; s++) {
			if (!listen_count[s]) {
				if (included[s]) { emit("监听待确认（include）", "-"); continue }
				listens[s,++listen_count[s]]="80"
			}
			for (l=1; l<=listen_count[s]; l++) {
				n=split(listens[s,l],parts,/[[:space:]]+/)
				address=parts[1]; protocol="http"
				if (has_ssl[s] ? legacy_ssl[s] : http_ssl) protocol="https"
				for (p=2; p<=n; p++) if (parts[p]=="ssl" || parts[p]=="quic") protocol="https"
				certificate=(protocol=="https" ? (cert[s] ? cert[s] : http_cert) : "-")
				if (!length(certificate)) certificate="?"
				if (address ~ /^unix:/) { emit("Unix socket（无 TCP 端口）", certificate); continue }
				if (address ~ /^[0-9]+$/) port=address+0
				else if (address ~ /:[0-9]+$/) { sub(/^.*:/,"",address); port=address+0 }
				else if (address ~ /^\[[0-9A-Fa-f:]+\]$/ || host_valid(address)) port=80
				else continue
				if (port<1 || port>65535) continue
				host=names[s]
				if (!length(host)) { emit(toupper(protocol) " :" port "（server_name 待确认）", certificate); continue }
				if (index(host,":")) host="[" host "]"
				emit(protocol "://" host ":" port, certificate)
			}
		}
		if (!emitted) emit("监听待确认", "-")
	}' "$1"
}

ldnmp_site_certificate_expiry() {
	local certificate="$1" expiry
	case "$certificate" in
		-) printf '%s\n' '-'; return ;;
		/etc/nginx/certs/*) certificate="/home/web/certs/${certificate#/etc/nginx/certs/}" ;;
	esac
	if [ ! -f "$certificate" ]; then printf '%s\n' '证书未找到/待确认'; return; fi
	expiry=$(openssl x509 -noout -enddate -in "$certificate" 2>/dev/null) || {
		printf '%s\n' '证书无法读取'; return
	}
	date -d "${expiry#notAfter=}" '+%Y-%m-%d' 2>/dev/null || printf '%s\n' '到期时间待确认'
}

ldnmp_site_table() {
	local conf name address certificate expiry
	printf '配置名（管理操作使用）%9s访问地址%38s证书到期时间\n' '' ''
	while IFS= read -r conf; do
		name="${conf##*/}"; name="${name%.conf}"
		name=$(printf '%s' "$name" | LC_ALL=C tr -d '\000-\037\177')
		while IFS=$'\t' read -r address certificate; do
			expiry=$(ldnmp_site_certificate_expiry "$certificate")
			printf '%-30s %-45s %s\n' "$name" "$address" "$expiry"
		done < <(ldnmp_site_config_endpoints "$conf")
	done < <(ldnmp_site_config_files)
}

ldnmp_web_status() {
	root_use
	while true; do
		local site_count=$(ldnmp_site_count)
		local output="${gl_lv}${site_count}${gl_bai}"

		local dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
		local db_count=$(docker exec mysql mysql -u root -p"$dbrootpasswd" -e "SHOW DATABASES;" 2> /dev/null | grep -Ev "Database|information_schema|mysql|performance_schema|sys" | wc -l)
		local db_output="${gl_lv}${db_count}${gl_bai}"

		clear
		send_stats "LDNMP站点管理"
		echo "LDNMP环境"
		echo "------------------------"
		ldnmp_v

		echo -e "站点: ${output}（按配置文件计数）"
		echo -e "------------------------"
		ldnmp_site_table

		echo "------------------------"
		echo ""
		echo -e "数据库: ${db_output}"
		echo -e "------------------------"
		local dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
		docker exec mysql mysql -u root -p"$dbrootpasswd" -e "SHOW DATABASES;" 2> /dev/null | grep -Ev "Database|information_schema|mysql|performance_schema|sys"

		echo "------------------------"
		echo ""
		echo "站点目录"
		echo "------------------------"
		echo -e "数据 ${gl_hui}/home/web/html${gl_bai}     证书 ${gl_hui}/home/web/certs${gl_bai}     配置 ${gl_hui}/home/web/conf.d${gl_bai}"
		echo "------------------------"
		echo ""
		echo "操作"
		echo "------------------------"
		echo "1.  申请/更新域名证书               2.  克隆站点域名"
		echo "3.  清理站点缓存                    4.  创建关联站点"
		echo "5.  查看访问日志                    6.  查看错误日志"
		echo "7.  编辑全局配置                    8.  编辑站点配置"
		echo "9.  管理站点数据库                  10. 查看站点分析报告"
		echo "------------------------"
		echo "20. 删除指定站点数据"
		echo "------------------------"
		echo "0. 返回上一级选单"
		echo "------------------------"
		read -e -p "请输入你的选择: " sub_choice
		case $sub_choice in
			1)
				send_stats "申请域名证书"
				read -e -p "请输入你的域名: " yuming
				install_certbot
				docker run --rm -v /etc/letsencrypt/:/etc/letsencrypt certbot/certbot delete --cert-name "$yuming" -n 2>/dev/null
				install_ssltls
				certs_status

				;;

			2)
				send_stats "克隆站点域名"
				read -e -p "请输入旧域名: " oddyuming
				read -e -p "请输入新域名: " yuming
				install_certbot
				install_ssltls
				certs_status


				add_db
				local odd_dbname=$(echo "$oddyuming" | sed -e 's/[^A-Za-z0-9]/_/g')
				local odd_dbname="${odd_dbname}"

				docker exec mysql mysqldump -u root -p"$dbrootpasswd" $odd_dbname | docker exec -i mysql mysql -u root -p"$dbrootpasswd" $dbname

				local tables=$(docker exec mysql mysql -u root -p"$dbrootpasswd" -D $dbname -e "SHOW TABLES;" | awk '{ if (NR>1) print $1 }')
				for table in $tables; do
					columns=$(docker exec mysql mysql -u root -p"$dbrootpasswd" -D $dbname -e "SHOW COLUMNS FROM $table;" | awk '{ if (NR>1) print $1 }')
					for column in $columns; do
						docker exec mysql mysql -u root -p"$dbrootpasswd" -D $dbname -e "UPDATE $table SET $column = REPLACE($column, '$oddyuming', '$yuming') WHERE $column LIKE '%$oddyuming%';"
					done
				done

				# 网站目录替换
				cp -r /home/web/html/$oddyuming /home/web/html/$yuming

				find /home/web/html/$yuming -type f -exec sed -i "s/$odd_dbname/$dbname/g" {} +
				find /home/web/html/$yuming -type f -exec sed -i "s/$oddyuming/$yuming/g" {} +

				cp /home/web/conf.d/$oddyuming.conf /home/web/conf.d/$yuming.conf
				sed -i "s/$oddyuming/$yuming/g" /home/web/conf.d/$yuming.conf

				cd /home/web && docker compose restart

				;;


			3)
				web_cache
				;;
			4)
				send_stats "创建关联站点"
				echo -e "为现有的站点再关联一个新域名用于访问"
				read -e -p "请输入现有的域名: " oddyuming
				read -e -p "请输入新域名: " yuming
				install_certbot
				install_ssltls
				certs_status

				cp /home/web/conf.d/$oddyuming.conf /home/web/conf.d/$yuming.conf
				sed -i "s|server_name $oddyuming|server_name $yuming|g" /home/web/conf.d/$yuming.conf
				sed -i "s|/etc/nginx/certs/${oddyuming}_cert.pem|/etc/nginx/certs/${yuming}_cert.pem|g" /home/web/conf.d/$yuming.conf
				sed -i "s|/etc/nginx/certs/${oddyuming}_key.pem|/etc/nginx/certs/${yuming}_key.pem|g" /home/web/conf.d/$yuming.conf

				docker exec nginx nginx -s reload

				;;
			5)
				send_stats "查看访问日志"
				tail -n 200 /home/web/log/nginx/access.log
				break_end
				;;
			6)
				send_stats "查看错误日志"
				tail -n 200 /home/web/log/nginx/error.log
				break_end
				;;
			7)
				send_stats "编辑全局配置"
				install nano
				nano /home/web/nginx.conf
				docker exec nginx nginx -s reload
				;;

			8)
				send_stats "编辑站点配置"
				read -e -p "编辑站点配置，请输入你要编辑的域名: " yuming
				install nano
				nano /home/web/conf.d/$yuming.conf
				docker exec nginx nginx -s reload
				;;
			9)
				phpmyadmin_upgrade
				break_end
				;;
			10)
				send_stats "查看站点数据"
				install goaccess
				goaccess --log-format=COMBINED /home/web/log/nginx/access.log
				;;

			20)
				web_del
				docker run --rm -v /etc/letsencrypt/:/etc/letsencrypt certbot/certbot delete --cert-name "$yuming" -n 2>/dev/null

				;;
			*)
				break  # 跳出循环，退出菜单
				;;
		esac
	done


}

ldnmp_tato() {
local site_count=$(ldnmp_site_count)
local output="${gl_lv}${site_count}${gl_bai}"

local dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml 2>/dev/null | tr -d '[:space:]')
if [ -n "$dbrootpasswd" ]; then
	local db_count=$(docker exec mysql mysql -u root -p"$dbrootpasswd" -e "SHOW DATABASES;" 2>/dev/null | grep -Ev "Database|information_schema|mysql|performance_schema|sys" | wc -l)
fi

local db_output="${gl_lv}${db_count}${gl_bai}"


if command -v docker &>/dev/null; then
	if docker ps --filter "name=nginx" --filter "status=running" | grep -q nginx; then
		echo -e "${gl_huang}------------------------"
		echo -e "${gl_lv}环境已安装${gl_bai}  站点: $output  数据库: $db_output"
	fi
fi

}

fix_phpfpm_conf() {
	local container_name=$1
	docker exec "$container_name" sh -c "mkdir -p /run/$container_name && chmod 777 /run/$container_name"
	docker exec "$container_name" sh -c "sed -i '1i [global]\\ndaemonize = no' /usr/local/etc/php-fpm.d/www.conf"
	docker exec "$container_name" sh -c "sed -i '/^listen =/d' /usr/local/etc/php-fpm.d/www.conf"
	docker exec "$container_name" sh -c "echo -e '\nlisten = /run/$container_name/php-fpm.sock\nlisten.owner = www-data\nlisten.group = www-data\nlisten.mode = 0777' >> /usr/local/etc/php-fpm.d/www.conf"
	docker exec "$container_name" sh -c "rm -f /usr/local/etc/php-fpm.d/zz-docker.conf"

	if [ "${2:-}" != container-only ]; then
		find /home/web/conf.d/ -type f -name "*.conf" -exec sed -i "s#fastcgi_pass ${container_name}:9000;#fastcgi_pass unix:/run/${container_name}/php-fpm.sock;#g" {} \;
	fi

}

kpanel_web_http_mode() {
	[ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ] && [ "${KJ_WEB_HTTP_ACTIVE:-0}" = "1" ]
}

kpanel_web_http_port_available() {
	local port="$1" mode listeners line pids pid owned
	mode=$(docker inspect --format '{{.HostConfig.NetworkMode}}' nginx 2>/dev/null) || mode=""
	if [ -n "$mode" ] && [ "$mode" != host ]; then
		docker port nginx "$port/tcp" 2>/dev/null | grep -Eq ":${port}$" && return 0
		echo "HTTP 端口 $port 尚未映射到 Nginx 容器。" >&2
		return 1
	fi
	command -v ss >/dev/null 2>&1 || { echo '检查 HTTP 端口需要 ss（iproute2）。' >&2; return 1; }
	listeners=$(ss -H -ltnp "sport = :$port") || return 1
	[ -n "$listeners" ] || return 0
	owned=$(docker top nginx -eo pid 2>/dev/null) || return 1
	while IFS= read -r line; do
		pids=$(printf '%s\n' "$line" | grep -oE 'pid=[0-9]+' | cut -d= -f2)
		[ -n "$pids" ] || return 1
		for pid in $pids; do
			printf '%s\n' "$owned" | grep -Eq "^[[:space:]]*${pid}[[:space:]]*$" || {
				echo "HTTP 端口 $port 已被其他服务占用。" >&2
				return 1
			}
		done
	done <<< "$listeners"
}

kpanel_web_http_wait_listener() {
	local hex attempt sockets
	printf -v hex '%04X' "$1"
	for attempt in {1..30}; do
		sockets=$(docker exec nginx cat /proc/net/tcp /proc/net/tcp6 2>/dev/null) || sockets=""
		if printf '%s\n' "$sockets" | awk -v port="$hex" '$4 == "0A" && $2 ~ ":" port "$" {found=1} END {exit !found}'; then
			return 0
		fi
		sleep 0.1
	done
	echo "Nginx 未能监听 HTTP 端口 $1。" >&2
	return 1
}

kpanel_run_http_site() (
	local http_port="${1:-}" command_name="${2:-}" domain="${3:-}" selector
	[[ "$http_port" =~ ^[0-9]{1,5}$ ]] && ((10#$http_port >= 1 && 10#$http_port <= 65535)) || return 64
	http_port=$((10#$http_port))
	[[ "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || return 64
	[ -z "${KJ_WEB_CERTIFICATE_FILE:-}${KJ_WEB_PRIVATE_KEY_FILE:-}" ] || return 64
	case "$command_name" in
		wp) selector=2 ;; discuz) selector=3 ;; kodbox) selector=4 ;;
		maccms) selector=5 ;; dujiaoka) selector=6 ;; flarum) selector=7 ;;
		typecho) selector=8 ;; linkstack) selector=9 ;; fastadmin) selector=10 ;; php-site) selector=20 ;;
		redirect-site) selector=22 ;; fd) selector=23 ;; domain-proxy) selector=24 ;;
		bitwarden-site) selector=25 ;; halo-site) selector=26 ;; ai-prompt) selector=27 ;;
		loadbalance-site) selector=28 ;; static-site) selector=30 ;; *) return 64 ;;
	esac
	local KJ_WEB_NONINTERACTIVE=1 KJ_WEB_HTTP_ACTIVE=1 KJ_WEB_HTTP_PORT="$http_port"
	local KJ_WEB_PROXY_HOST="" KJ_WEB_PROXY_PORT=""
	if [ "$selector" = 23 ]; then
		[ "$#" = 5 ] || return 64
		KJ_WEB_PROXY_HOST="$4" KJ_WEB_PROXY_PORT="$5"
	elif [ "$selector" = 22 ]; then
		[ "$#" = 3 ] || [ "$#" = 4 ] || return 64
	else
		[ "$#" = 3 ] || return 64
	fi
	# Acquire the same environment lock before checking or creating any artifacts.
	mkdir -p /run/lock || return 1
	local http_lock_fd
	exec {http_lock_fd}>/run/lock/kejilion-web-environment.lock || return 1
	flock -n "$http_lock_fd" || return 75
	[ ! -e "/home/web/conf.d/$domain.conf" ] && [ ! -L "/home/web/conf.d/$domain.conf" ] &&
		[ ! -e "/home/web/html/$domain" ] && [ ! -L "/home/web/html/$domain" ] || return 1
	kpanel_web_http_port_available "$http_port" || return 1
	local http_complete=0 http_nginx_was_running
	http_nginx_was_running=$(docker inspect --format '{{.State.Running}}' nginx 2>/dev/null) || http_nginx_was_running=false
	trap 'if [ "$http_complete" != 1 ]; then
		if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ]; then
			if [[ "${KJ_WEB_ACCESS_PUBLISHED_HASH:-}" =~ ^[a-f0-9]{64}$ ]]; then
				printf '\''{"operation":"quarantine","configName":"%s.conf","configVersion":"%s"}'\'' "$domain" "$KJ_WEB_ACCESS_PUBLISHED_HASH" | kpanel_web_access_password >/dev/null ||
					echo "无法确认受保护的站点入口已撤回，请检查网站状态。" >&2
			fi
		elif [ -f "/home/web/conf.d/$domain.conf" ] && [ ! -L "/home/web/conf.d/$domain.conf" ]; then
			rm -f -- "/home/web/conf.d/$domain.conf"
		fi
		if [ "$http_nginx_was_running" = true ] &&
			[ "$(docker inspect --format "{{.State.Running}}" nginx 2>/dev/null)" != true ]; then
			docker start nginx >/dev/null 2>&1 || echo "恢复原 Nginx 容器失败，请检查容器日志。" >&2
		fi
		docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1 ||
			echo "本次 HTTP 配置已撤回，原 Nginx 重载失败，请检查容器日志。" >&2
	fi' EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	local KJ_WEB_RECIPE="$selector" KJ_WEB_DOMAIN="$domain" KJ_WEB_REDIRECT_TARGET=""
	if [ "$selector" = 22 ] && [ "$#" = 4 ]; then
		KJ_WEB_REDIRECT_TARGET="${4,,}"
		kpanel_web_redirect_target_valid "$KJ_WEB_REDIRECT_TARGET" &&
			[ "$KJ_WEB_REDIRECT_TARGET" != "${domain,,}" ] || return 64
	fi
	linux_ldnmp || return $?
	docker exec nginx nginx -t && kpanel_web_reload_site || return 1
	kpanel_web_http_wait_listener "$http_port" || return 1
	kpanel_web_http_port_available "$http_port" || return 1
	open_port "$http_port" || return 1
	http_complete=1
)

kpanel_web_http_config() (
	local conf="${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/${yuming}.conf}" candidate mode
	[ -f "$conf" ] && [ ! -L "$conf" ] || return 1
	mode=$(docker inspect --format '{{.HostConfig.NetworkMode}}' nginx) || return 1
	if [ "$mode" != host ]; then
		docker port nginx "${KJ_WEB_HTTP_PORT}/tcp" 2>/dev/null | grep -Eq ":${KJ_WEB_HTTP_PORT}$" || {
			echo "HTTP 端口 ${KJ_WEB_HTTP_PORT} 尚未映射到 Nginx 容器，请先配置相同端口映射。" >&2
			return 1
		}
	fi
	candidate=$(mktemp "${conf}.http.XXXXXX") || return 1
	trap 'rm -f -- "$candidate"' EXIT
	awk -v port="$KJ_WEB_HTTP_PORT" '
		/^[[:space:]]*server[[:space:]]*\{/ {
			servers++; print; print "    listen " port ";"; print "    listen [::]:" port ";"; next
		}
		/^[[:space:]]*if[[:space:]]*\(\$scheme = http\)[[:space:]]*\{/ { redirect=1; next }
		redirect { if ($0 ~ /^[[:space:]]*}/) redirect=0; next }
		/^[[:space:]]*(listen|ssl_[a-z_]+|http2|http3|quic_[a-z_]+)[[:space:]]/ { next }
		/^[[:space:]]*add_header[[:space:]]+(Alt-Svc|Strict-Transport-Security)[[:space:]]/ { next }
		{
			sub(/fastcgi_param[[:space:]]+HTTPS[[:space:]]+on;/, "fastcgi_param HTTPS off;")
			sub(/proxy_set_header[[:space:]]+Host[[:space:]]+\$host;/, "proxy_set_header Host $http_host;")
			print
		}
		END { if (servers != 1 || redirect) exit 1 }
	' "$conf" > "$candidate" || return 1
	chmod "$(stat -c '%a' "$conf")" "$candidate" && mv -f -- "$candidate" "$conf"
)

kpanel_web_redirect_target_valid() {
	local target="${1:-}" label
	[ ${#target} -le 253 ] && [[ "$target" == *.* ]] || return 1
	[[ "$target" =~ ^[a-zA-Z0-9.-]+$ ]] && [[ "$target" != *..* ]] || return 1
	local -a labels
	IFS=. read -r -a labels <<< "$target"
	[[ "$target" != *. ]] || return 1
	for label in "${labels[@]}"; do
		[ ${#label} -le 63 ] && [[ "$label" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?$ ]] || return 1
	done
	[[ "${labels[-1]}" =~ [a-zA-Z] ]]
}

kpanel_run_web_recipe_cli() {
	local selector="${1:-}"
	local domain="${2:-}"
	local KJ_WEB_REDIRECT_TARGET=""
	if [ "$selector" = "22" ] && [ "$#" -eq 3 ]; then
		KJ_WEB_REDIRECT_TARGET="${3,,}"
		if ! kpanel_web_redirect_target_valid "$KJ_WEB_REDIRECT_TARGET" ||
			[ "$KJ_WEB_REDIRECT_TARGET" = "${domain,,}" ]; then
			echo "KPANEL_PROGRESS 100 跳转目标必须是不同于原域名的有效域名"
			return 64
		fi
	elif [ "$#" -ne 2 ]; then
		echo "用法: k <建站命令> <域名>"
		return 64
	fi
	KJ_WEB_NONINTERACTIVE=1
	KJ_WEB_RECIPE="$selector"
	KJ_WEB_DOMAIN="$domain"
	mkdir -p /run/lock
	local lock_fd rc
	exec {lock_fd}>/run/lock/kejilion-web-environment.lock
	if ! flock -n "$lock_fd"; then
		echo "已有网站或 LDNMP 环境任务正在执行" >&2
		exec {lock_fd}>&-
		return 75
	fi
	linux_ldnmp
	rc=$?
	flock -u "$lock_fd"
	exec {lock_fd}>&-
	return "$rc"
}

kpanel_web_recipe_requires_document_root() {
	case "${1:-}" in
		2|3|4|5|6|7|8|9|10|20|25|26|27|30) return 0 ;;
		*) return 1 ;;
	esac
}

kpanel_ldnmp_escape() {
	local value="${1:-}"
	value=${value//\\/\\\\}; value=${value//\"/\\\"}
	value=${value//$'\n'/\\n}; value=${value//$'\r'/}
	printf '%s' "$value"
}

kpanel_ldnmp_event() {
	if [ "${KJ_LDNMP_MENU:-0}" = 1 ]; then printf '%s\n' "$3"; return; fi
	printf 'KPANEL_LDNMP_EVENT {"stage":"%s","progress":%s,"message":"%s"}\n' \
		"$(kpanel_ldnmp_escape "$1")" "$2" "$(kpanel_ldnmp_escape "$3")"
}

kpanel_ldnmp_result() {
	if [ "${KJ_LDNMP_MENU:-0}" = 1 ]; then return; fi
	local payload
	payload=$(printf '{"status":"%s","action":"%s","message":"%s","finishedAt":"%s"}' \
		"$1" "$2" "$(kpanel_ldnmp_escape "$3")" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')")
	printf 'KPANEL_LDNMP_RESULT %s\n' "$payload"
	case "${KJ_LDNMP_RECEIPT:-}" in
		/var/lib/kejilion-panel/environment-jobs/*.receipt|/home/docker/kpanel/data/agent/environment-jobs/*.receipt)
			umask 077
			printf '%s\n' "$payload" > "${KJ_LDNMP_RECEIPT}.tmp.$$" &&
				mv -f "${KJ_LDNMP_RECEIPT}.tmp.$$" "$KJ_LDNMP_RECEIPT"
			;;
	esac
}

kpanel_ldnmp_component() {
	local name="$1" required="$2" exists=false running=false state=absent image="" version="" digest=""
	if docker inspect "$name" >/dev/null 2>&1; then
		exists=true
		state=$(docker inspect -f '{{.State.Status}}' "$name" 2>/dev/null)
		image=$(docker inspect -f '{{.Config.Image}}' "$name" 2>/dev/null)
		digest=$(docker image inspect -f '{{index .RepoDigests 0}}' "$image" 2>/dev/null)
		[ "$state" = running ] && running=true
		case "$name" in
			nginx) version=$(docker exec nginx nginx -v 2>&1 | sed -n 's#.*nginx/##p' | head -1) ;;
			php|php74) version=$(docker exec "$name" php -r 'echo PHP_VERSION;' 2>/dev/null) ;;
			redis) version=$(docker exec redis redis-server -v 2>/dev/null | sed -n 's/.*v=\([^ ]*\).*/\1/p') ;;
			mysql)
				local password
				password=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml 2>/dev/null | tr -d '[:space:]')
				[ -n "$password" ] && version=$(docker exec mysql mysql -u root -p"$password" -Nse 'SELECT VERSION();' 2>/dev/null)
				;;
		esac
	fi
	printf '{"name":"%s","required":%s,"exists":%s,"running":%s,"state":"%s","image":"%s","version":"%s","repoDigest":"%s","updateStatus":"unknown","updateReason":"Registry 状态仅在更新任务中实时确认"}' \
		"$name" "$required" "$exists" "$running" "$(kpanel_ldnmp_escape "$state")" \
		"$(kpanel_ldnmp_escape "$image")" "$(kpanel_ldnmp_escape "$version")" "$(kpanel_ldnmp_escape "$digest")"
}

kpanel_ldnmp_site_jail_json() {
	local jail="$1" running="${2:-false}" status="" jails="" value="" current=0 total=0
	if [ "$running" = true ] && jails=$(fail2ban-client status 2>/dev/null) &&
		printf '%s\n' "$jails" | sed -n 's/^.*Jail list:[[:space:]]*//p' | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -Fxq -- "$jail" &&
		status=$(fail2ban-client status "$jail" 2>/dev/null); then
		value=$(printf '%s\n' "$status" | awk -F: '/Currently banned[[:space:]]*:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}')
		case "$value" in ''|*[!0-9]*) value=0 ;; esac
		current="$value"
		value=$(printf '%s\n' "$status" | awk -F: '/Total banned[[:space:]]*:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}')
		case "$value" in ''|*[!0-9]*) value=0 ;; esac
		total="$value"
		printf '{"name":"%s","available":true,"currentlyBanned":%s,"totalBanned":%s}' "$jail" "$current" "$total"
	else
		printf '{"name":"%s","available":false,"currentlyBanned":0,"totalBanned":0}' "$jail"
	fi
}

kpanel_ldnmp_migration_json() {
	local raw="${1:-}" fallback='{"state":"current","importedRecords":0,"apiJailEnabled":false,"legacyCFDetected":false,"cfReentryRequired":false,"legacyReconcilerStopped":false}'
	[ -n "$raw" ] || { printf '%s' "$fallback"; return 0; }
	printf '%s' "$raw" | "$WAF_PYTHON" -I -c '
import json,sys
root=json.load(sys.stdin)
s=root.get("migration")
if not isinstance(s,dict):
 print(json.dumps({"state":"unknown","importedRecords":0,"apiJailEnabled":False,"legacyCFDetected":False,"cfReentryRequired":False,"legacyReconcilerStopped":False},separators=(",",":")));raise SystemExit
state=s.get("state","unknown")
if state=="legacy-ready": state="legacy-pending"
if state not in {"current","legacy-pending","legacy-imported","legacy-compatible"}: state="unknown"
try: imported=int(s.get("importedRecords",0))
except (TypeError,ValueError): imported=0
if imported<0 or imported>10000: imported=0
out={"state":state,"importedRecords":imported,"apiJailEnabled":s.get("apiJailEnabled") is True,"legacyCFDetected":s.get("legacyCFDetected") is True,"cfReentryRequired":s.get("cfReentryRequired") is True,"legacyReconcilerStopped":s.get("legacyReconcilerStopped") is True}
print(json.dumps(out,separators=(",",":")))' 2>/dev/null || printf '{"state":"unknown","importedRecords":0,"apiJailEnabled":false,"legacyCFDetected":false,"cfReentryRequired":false,"legacyReconcilerStopped":false}'
}

kpanel_ldnmp_fail2ban_logs_json() {
	local log_file="${1:-/var/log/fail2ban.log}" available=false separator="" line escaped
	local -a lines=()
	if [ -r "$log_file" ]; then
		available=true
		mapfile -t lines < <(tail -n 500 "$log_file" 2>/dev/null | grep -F -e '[waf-attack]' -e '[waf-rate]' -e '[waf-api-invalid]' | tail -n 20)
	fi
	printf '{"available":%s,"entries":[' "$available"
	for line in "${lines[@]}"; do
		line=$(printf '%s' "$line" | LC_ALL=C tr -d '\001-\010\013\014\016-\037')
		line="${line:0:1024}"
		escaped=$(kpanel_ldnmp_escape "$line")
		printf '%s"%s"' "$separator" "$escaped"
		separator=,
	done
	printf ']}'
}

kpanel_ldnmp_ddos_rules_present() {
	local count=0
	iptables -C DOCKER-USER -p tcp --syn -m limit --limit 500/s --limit-burst 100 -j ACCEPT >/dev/null 2>&1 && count=$((count + 1))
	iptables -C DOCKER-USER -p tcp --syn -j DROP >/dev/null 2>&1 && count=$((count + 1))
	iptables -C DOCKER-USER -p udp -m limit --limit 3000/s -j ACCEPT >/dev/null 2>&1 && count=$((count + 1))
	iptables -C DOCKER-USER -p udp -j DROP >/dev/null 2>&1 && count=$((count + 1))
	iptables -C INPUT -p tcp --syn -m limit --limit 500/s --limit-burst 100 -j ACCEPT >/dev/null 2>&1 && count=$((count + 1))
	iptables -C INPUT -p tcp --syn -j DROP >/dev/null 2>&1 && count=$((count + 1))
	iptables -C INPUT -p udp -m limit --limit 3000/s -j ACCEPT >/dev/null 2>&1 && count=$((count + 1))
	iptables -C INPUT -p udp -j DROP >/dev/null 2>&1 && count=$((count + 1))
	printf '%s' "$count"
}

kpanel_ldnmp_cloudflare_status_json() {
	local raw="${1:-}" status='{"mode":"local","configured":false,"running":false,"healthy":false,"pending":false,"cleanupPending":false,"activeBans":0}'
	[ -n "$raw" ] || { printf '%s' "$status"; return 0; }
	status=$(printf '%s' "$raw" | "$WAF_PYTHON" -I -c '
import json,sys
s=json.load(sys.stdin)
mode=s.get("mode")
if mode not in {"cloudflare","local"}: mode="unknown"
try: active=int(s.get("activeBans",0))
except (TypeError,ValueError): active=0
if active < 0 or active > 1000000: active=0
out={"mode":mode,"configured":s.get("configured") is True,"running":s.get("running") is True,"healthy":s.get("healthy") is True,"pending":s.get("pending") is True,"cleanupPending":s.get("cleanupPending") is True,"activeBans":active}
print(json.dumps(out,separators=(",",":")))' 2>/dev/null) || status='{"mode":"unknown","configured":false,"running":false,"healthy":false,"pending":false,"cleanupPending":false,"activeBans":0}'
	printf '%s' "$status"
}

kpanel_ldnmp_cloudflare_shield_off() {
	local current="" updated="" listing="" script_path="${1:-/root/CF-Under-Attack.sh}"
	command -v crontab >/dev/null 2>&1 || return 1
	if listing=$(crontab -l 2>&1); then
		current="$listing"
	else
		if [[ "$listing" == *"no crontab for "* ]] || [[ "$listing" == *"can't open "* && "$listing" == *"No such file or directory"* ]]; then
		current=""
		else
			return 1
		fi
	fi
	updated=$(printf '%s\n' "$current" | grep -Fv 'CF-Under-Attack.sh') || true
	if [ "$updated" != "$current" ]; then
		printf '%s\n' "$updated" | crontab - || return 1
	fi
	rm -f -- "$script_path"
}

kpanel_ldnmp_protection_json() {
	local waf="$1" waf_mode="$2" fail2ban_installed=false fail2ban=false
	local cf_raw="" cf_json cf_status_known=false cloudflare=false ddos_count=0 ddos=false ddos_rules_available=false shield_scheduled=false shield_script=false shield_available=false cron_listing=""
	local first="" second="" third="" logs="" migration_json='{"state":"current","importedRecords":0,"apiJailEnabled":false,"legacyCFDetected":false,"cfReentryRequired":false,"legacyReconcilerStopped":false}' legacy_cf=false
	command -v fail2ban-client >/dev/null 2>&1 && fail2ban_installed=true
	if [ "$fail2ban_installed" = true ] && fail2ban-client ping >/dev/null 2>&1; then fail2ban=true; fi
	first=$(kpanel_ldnmp_site_jail_json waf-attack "$fail2ban")
	second=$(kpanel_ldnmp_site_jail_json waf-rate "$fail2ban")
	third=$(kpanel_ldnmp_site_jail_json waf-api-invalid "$fail2ban")
	logs=$(kpanel_ldnmp_fail2ban_logs_json)
	if { [ -f /home/web/config/waf/ban-cf.json ] || [ -f /home/web/config/waf/ban-migration.json ]; } && shared_waf_cached >/dev/null 2>&1; then
		cf_raw=$(shared_waf ban-status 2>/dev/null) || cf_raw=""
		[ -n "$cf_raw" ] && cf_status_known=true
		[ -n "$cf_raw" ] && migration_json=$(kpanel_ldnmp_migration_json "$cf_raw")
	fi
	if [ ! -f /home/web/config/waf/ban-migration.json ] && [ ! -f /home/web/config/waf/ban-cf.json ]; then
		if [ -f /home/web/config/waf/state.json ] || [ -f /etc/fail2ban/jail.d/zz-waf-api-invalid.local ] ||
		   [ -f /etc/systemd/system/kejilion-waf.service ] || [ -f /etc/fail2ban/action.d/cloudflare-docker.conf ] ||
		   grep -Fq '# Managed shared WAF; only trusted defence events, isolated by canonical site and client.' /etc/fail2ban/jail.d/zz-waf-managed.local 2>/dev/null; then
			[ -e /etc/fail2ban/action.d/cloudflare-docker.conf ] && legacy_cf=true
			migration_json=$(printf '{"state":"legacy-pending","importedRecords":0,"apiJailEnabled":false,"legacyCFDetected":%s,"cfReentryRequired":%s,"legacyReconcilerStopped":false}' "$legacy_cf" "$legacy_cf")
			if shared_waf_cached >/dev/null 2>&1; then
				cf_raw=$(shared_waf ban-preflight 2>/dev/null) || cf_raw=""
				[ -n "$cf_raw" ] && migration_json=$(kpanel_ldnmp_migration_json "$cf_raw")
			fi
		fi
	fi
	if { [ -f /home/web/config/waf/ban-migration.json ] || [ -f /home/web/config/waf/ban-cf.json ]; } && [ "$cf_status_known" = false ]; then
		migration_json='{"state":"unknown","importedRecords":0,"apiJailEnabled":false,"legacyCFDetected":false,"cfReentryRequired":false,"legacyReconcilerStopped":false}'
	fi
	cf_json=$(kpanel_ldnmp_cloudflare_status_json "$cf_raw")
	if [ -f /home/web/config/waf/ban-cf.json ] && [ "$cf_status_known" = false ]; then
		cf_json='{"mode":"unknown","configured":false,"running":false,"healthy":false,"pending":false,"cleanupPending":false,"activeBans":0}'
	fi
	if [ -n "$cf_raw" ] && printf '%s' "$cf_json" | "$WAF_PYTHON" -I -c 'import json,sys; s=json.load(sys.stdin); sys.exit(not (s["mode"]=="cloudflare" and s["healthy"]))' 2>/dev/null; then
		cloudflare=true
	else
		cloudflare=false
	fi
	command -v iptables >/dev/null 2>&1 && ddos_rules_available=true
	ddos_count=$(kpanel_ldnmp_ddos_rules_present)
	[ "$ddos_count" -eq 8 ] && ddos=true
	[ -f /root/CF-Under-Attack.sh ] && shield_script=true
	if command -v crontab >/dev/null 2>&1; then
		if cron_listing=$(crontab -l 2>&1); then
			shield_available=true
		elif [[ "$cron_listing" == *"no crontab for "* ]] || [[ "$cron_listing" == *"can't open "* && "$cron_listing" == *"No such file or directory"* ]]; then
			shield_available=true
			cron_listing=""
		fi
		if [ "$shield_available" = true ]; then
			printf '%s' "$cron_listing" | grep -Fq 'CF-Under-Attack.sh' && shield_scheduled=true
		fi
	fi
	printf '{"fail2ban":%s,"fail2banInstalled":%s,"waf":%s,"wafMode":"%s","cloudflare":%s,"cloudflareStatus":%s,"banMigration":%s,"ddos":%s,"ddosRuleCount":%s,"ddosRuleExpected":8,"ddosRulesAvailable":%s,"cloudflareShield":{"available":%s,"scheduled":%s,"scriptPresent":%s},"siteJails":[%s,%s,%s],"fail2banLogs":%s}' \
		"$fail2ban" "$fail2ban_installed" "$waf" "$(kpanel_ldnmp_escape "$waf_mode")" "$cloudflare" "$cf_json" \
		"$migration_json" "$ddos" "$ddos_count" "$ddos_rules_available" "$shield_available" "$shield_scheduled" "$shield_script" "$first" "$second" "$third" "$logs"
}

ldnmp_environment_status() {
	local count=0 running=0 state=absent profile=none health=unknown
	for name in nginx mysql php redis; do
		docker inspect "$name" >/dev/null 2>&1 && count=$((count + 1))
		[ "$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null)" = true ] && running=$((running + 1))
	done
	if [ "$count" -eq 4 ]; then state=installed; profile=full
	elif [ "$count" -eq 1 ] && docker inspect nginx >/dev/null 2>&1; then state=installed; profile=nginx
	elif [ "$count" -gt 0 ] || [ -d /home/web ]; then state=partial; profile=custom
	fi
	if { [ "$profile" = full ] && [ "$running" -eq 4 ]; } ||
		{ [ "$profile" = nginx ] && [ "$running" -eq 1 ]; }; then health=healthy
	elif [ "$state" != absent ]; then health=degraded
	fi

	local compose=false nginx_ok=false sites=0 databases=0 certificates=0 bytes=0
	[ -f /home/web/docker-compose.yml ] &&
		docker compose -f /home/web/docker-compose.yml config -q >/dev/null 2>&1 && compose=true
	docker exec nginx nginx -t >/dev/null 2>&1 && nginx_ok=true
	sites=$(ldnmp_site_count)
	[ -d /home/web/certs ] && certificates=$(find /home/web/certs -maxdepth 1 -type f -name '*_cert.pem' 2>/dev/null | wc -l)
	if docker inspect mysql >/dev/null 2>&1; then
		local password
		password=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml 2>/dev/null | tr -d '[:space:]')
		[ -n "$password" ] && databases=$(docker exec mysql mysql -u root -p"$password" -Nse 'SHOW DATABASES;' 2>/dev/null |
			grep -Ev '^(information_schema|mysql|performance_schema|sys)$' | wc -l)
	fi
	[ -d /home/web ] && bytes=$(du -sb /home/web 2>/dev/null | awk '{print $1}')
	local resource=""
	command -v sha256sum >/dev/null 2>&1 && resource=$(
		{ [ -f /home/web/docker-compose.yml ] && sha256sum /home/web/docker-compose.yml
		  [ -f /home/web/nginx.conf ] && sha256sum /home/web/nginx.conf
		  docker inspect -f '{{.Id}} {{.Image}} {{.State.Status}}' nginx mysql php php74 redis 2>/dev/null; } |
			sha256sum | awk '{print $1}'
	)
	local waf=false waf_mode=off mode=custom gzip=false brotli=false zstd=false protection_json
	grep -qE '^[[:space:]]*modsecurity on;' /home/web/nginx.conf 2>/dev/null && waf=true
	if [ -f /home/web/config/waf/policy.json ]; then
		waf_mode=$(shared_waf_mode 2>/dev/null) || waf_mode=unknown
		case "$waf_mode" in on) waf=true ;; *) waf=false ;; esac
	elif [ "$waf" = true ]; then waf_mode=legacy; fi
	protection_json=$(kpanel_ldnmp_protection_json "$waf" "$waf_mode")
	# DDoS status is counted from all fixed rules in kpanel_ldnmp_protection_json.
	docker exec mysql grep -q 4096M /etc/mysql/conf.d/custom_mysql_config.cnf 2>/dev/null && mode=high
	[ "$mode" = custom ] && docker exec mysql test -f /etc/mysql/conf.d/custom_mysql_config.cnf >/dev/null 2>&1 && mode=standard
	grep -qE '^[[:space:]]*gzip[[:space:]]+on;' /home/web/nginx.conf 2>/dev/null && gzip=true
	grep -qE '^[[:space:]]*brotli[[:space:]]+on;' /home/web/nginx.conf 2>/dev/null && brotli=true
	grep -qE '^[[:space:]]*zstd[[:space:]]+on;' /home/web/nginx.conf 2>/dev/null && zstd=true
	local latest=""
	latest=$(find /home -maxdepth 1 -type f -name 'web_*.tar.gz' -printf '%f\n' 2>/dev/null | sort -r | head -1)
	local port_conflicts="" separator="" port listener
	for port in 80 443; do
		listener=$(ss -ltnp 2>/dev/null | awk -v suffix=":${port}" '$4 ~ suffix"$" {print; exit}')
		if [ -n "$listener" ]; then
			port_conflicts="${port_conflicts}${separator}\"$(kpanel_ldnmp_escape "$listener")\""
			separator=","
		fi
	done
	printf '{"protocolVersion":"1","state":"%s","profile":"%s","health":"%s","webRoot":"/home/web","diskBytes":%s,"siteCount":%s,"databaseCount":%s,"certificateCount":%s,"composeValid":%s,"nginxValid":%s,"resourceVersion":"%s","scriptVersion":"%s","latestBackup":"%s","portConflicts":[%s],"components":[' \
		"$state" "$profile" "$health" "${bytes:-0}" "${sites:-0}" "${databases:-0}" "${certificates:-0}" \
		"$compose" "$nginx_ok" "$resource" "$sh_v" "$(kpanel_ldnmp_escape "$latest")" "$port_conflicts"
	kpanel_ldnmp_component nginx true; printf ','; kpanel_ldnmp_component mysql true; printf ','
	kpanel_ldnmp_component php true; printf ','; kpanel_ldnmp_component php74 false; printf ','
	kpanel_ldnmp_component redis true
	printf '],"protection":%s,"optimization":{"mode":"%s","gzip":%s,"brotli":%s,"zstd":%s},"observedAt":"%s"}\n' \
		"$protection_json" "$mode" "$gzip" "$brotli" "$zstd" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
}

ldnmp_environment_catalog() {
	printf '%s\n' '{"protocolVersion":"1","installProfiles":[{"id":"full","label":"完整 LDNMP"},{"id":"nginx","label":"仅 Nginx"}],"protectionActions":["fail2ban-install","fail2ban-uninstall","unban-all","waf-on","waf-off","ddos-on","ddos-off","cloudflare-fail2ban","cloudflare-off","cloudflare-shield","cloudflare-shield-off"],"optimizationActions":["standard","high","gzip-on","gzip-off","brotli-on","brotli-off","zstd-on","zstd-off"],"updateComponents":[{"id":"nginx","versions":["latest"]},{"id":"mysql","versions":["latest","8.0","8.3","8.4","9.0"]},{"id":"php","versions":["7.4","8.0","8.1","8.2","8.3"]},{"id":"redis","versions":["latest"]},{"id":"all","versions":["latest"]}]}'
}

ldnmp_environment_install() {
	local profile="${1:-full}" states
	kpanel_ldnmp_event preflight 5 "正在检查安装条件"
	case "$profile" in
		full) kpanel_ldnmp_event install 15 "正在安装完整 LDNMP"; ldnmp_install_all || return $? ;;
		nginx) kpanel_ldnmp_event install 15 "正在安装 Nginx"; nginx_install_all || return $? ;;
		*) echo "不支持的安装形态" >&2; return 2 ;;
	esac
	kpanel_ldnmp_event verify 90 "正在验证环境"
	docker exec nginx nginx -t >/dev/null 2>&1 || return 1
	docker compose -f /home/web/docker-compose.yml config -q || return 1
	if [ "$profile" = full ]; then
		states=$(docker inspect -f '{{.State.Running}}' nginx mysql php redis 2>/dev/null) || return 1
		[ "$(printf '%s\n' "$states" | sed '/^$/d' | wc -l)" -eq 4 ] || return 1
		printf '%s\n' "$states" | grep -qxv true && return 1
	fi
	return 0
}

cf_shield_install_script() {
	(
	set -euo pipefail
	local email="${1:-}" token="${2:-}" zone="${3:-}"
	local target="${4:-/root/CF-Under-Attack.sh}" directory revision expected_sha url download stage actual_sha size line
	local quoted_email quoted_token quoted_zone
	local gh_prefix="${gh_proxy:-https://}"
	[ -n "$email" ] && [ -n "$token" ] && [ -n "$zone" ] || { echo "Cloudflare 凭据不能为空" >&2; exit 1; }
	[[ "$email$token$zone" != *$'\n'* && "$email$token$zone" != *$'\r'* ]] || { echo "Cloudflare 凭据格式无效" >&2; exit 1; }
	[ "${#email}" -le 320 ] && [ "${#token}" -le 512 ] && [ "${#zone}" -le 128 ] || { echo "Cloudflare 凭据长度超限" >&2; exit 1; }
	printf -v quoted_email '%q' "$email"
	printf -v quoted_token '%q' "$token"
	printf -v quoted_zone '%q' "$zone"
	revision='f02b7b8d59fd090006304a998ea2b3410ae5f736'
	expected_sha='781265062ba74bdeccb443177a9580190942c379dbe1e19a78ba1c774400086c'
	directory=$(dirname -- "$target")
	[ -d "$directory" ] && [ ! -L "$directory" ] || { echo "Cloudflare 防护目录无效" >&2; exit 1; }
	download=$(mktemp "$directory/.CF-Under-Attack.download.XXXXXX") || exit 1
	stage=$(mktemp "$directory/.CF-Under-Attack.stage.XXXXXX") || { rm -f -- "$download"; exit 1; }
	trap 'rm -f -- "$download" "$stage"' EXIT
	url="${gh_prefix}raw.githubusercontent.com/kejilion/sh/${revision}/CF-Under-Attack.sh"
	if ! curl --fail --location --silent --show-error --connect-timeout 10 --max-time 45 --output "$download" "$url"; then
		echo "Cloudflare 五秒盾脚本下载失败" >&2
		exit 1
	fi
	size=$(wc -c < "$download")
	[[ "$size" =~ ^[0-9]+$ ]] && [ "$size" -le 65536 ] || { echo "Cloudflare 五秒盾脚本大小异常" >&2; exit 1; }
	actual_sha=$(sha256sum -- "$download" | awk '{print $1}')
	[ "$actual_sha" = "$expected_sha" ] || { echo "Cloudflare 五秒盾脚本摘要校验失败" >&2; exit 1; }
	grep -Fxq 'EMAIL="AAAA"' "$download" && grep -Fxq 'API_KEY="BBBB"' "$download" && grep -Fxq 'ZONE_ID="CCCC"' "$download" || {
		echo "Cloudflare 五秒盾脚本占位符异常" >&2; exit 1;
	}
	while IFS= read -r line || [[ -n "$line" ]]; do
		case "$line" in
			'EMAIL="AAAA"') printf 'EMAIL=%s\n' "$quoted_email" ;;
			'API_KEY="BBBB"') printf 'API_KEY=%s\n' "$quoted_token" ;;
			'ZONE_ID="CCCC"') printf 'ZONE_ID=%s\n' "$quoted_zone" ;;
			*) printf '%s\n' "$line" ;;
		esac
	done < "$download" > "$stage"
	grep -Fxq -- "EMAIL=$quoted_email" "$stage" && grep -Fxq -- "API_KEY=$quoted_token" "$stage" && grep -Fxq -- "ZONE_ID=$quoted_zone" "$stage" || {
		echo "Cloudflare 五秒盾凭据写入失败" >&2; exit 1;
	}
	chmod 700 "$stage"
	bash -n "$stage" || { echo "Cloudflare 五秒盾脚本语法校验失败" >&2; exit 1; }
	mv -f -- "$stage" "$target"
	)
}

ldnmp_protection_action_apply() {
	local cfuser="" cftoken="" cfzone=""
	case "$1" in
		fail2ban-install) web_ban_install ;;
		fail2ban-uninstall) web_ban_remove || return $?; remove fail2ban; rm -rf /etc/fail2ban ;;
		unban-all) web_ban_clear ;;
		cloudflare-off) shared_waf cf-off ;;
		cloudflare-shield-off) kpanel_ldnmp_cloudflare_shield_off ;;
		waf-on) nginx_waf on ;; waf-off) nginx_waf off ;;
		ddos-on) enable_ddos_defense ;; ddos-off) disable_ddos_defense ;;
		cloudflare-fail2ban|cloudflare-shield)
			case "${KJ_LDNMP_SECRET_FILE:-}" in
				/var/lib/kejilion-panel/environment-jobs/*.secret) ;;
				*) echo "Cloudflare 凭据通道无效" >&2; return 2 ;;
			esac
			[ -f "$KJ_LDNMP_SECRET_FILE" ] && [ ! -L "$KJ_LDNMP_SECRET_FILE" ] || return 2
			IFS= read -r cfuser < "$KJ_LDNMP_SECRET_FILE"
			cftoken=$(sed -n '2p' "$KJ_LDNMP_SECRET_FILE")
			cfzone=$(sed -n '3p' "$KJ_LDNMP_SECRET_FILE")
			rm -f -- "$KJ_LDNMP_SECRET_FILE"
			[ -n "$cftoken" ] || return 2
			if [ "$1" = cloudflare-fail2ban ]; then
				web_cf_enable "$cfuser" "$cftoken" || return $?
			else
				[ -n "$cfzone" ] || return 2
				cd /root || return 1
				install jq bc
				check_crontab_installed
				cf_shield_install_script "$cfuser" "$cftoken" "$cfzone" || return $?
				local cron_job="*/5 * * * * /root/CF-Under-Attack.sh"
				(crontab -l 2>/dev/null | grep -Fv "/root/CF-Under-Attack.sh"; echo "$cron_job") | crontab -
			fi
			;;
		*) echo "不支持的防护动作" >&2; return 2 ;;
	esac
}

ldnmp_protection_action() {
	# Shared WAF owns its full configuration transaction and readiness verification.
	# The legacy snapshot below cannot restore that write set and must not wrap it.
	case "$1" in
		waf-on) nginx_waf on; return $? ;; waf-off) nginx_waf off; return $? ;;
		fail2ban-install|fail2ban-uninstall|cloudflare-fail2ban|cloudflare-off|cloudflare-shield-off|unban-all)
			ldnmp_protection_action_apply "$@"; return $? ;;
	esac
	local action="$1" snapshot rc=0 fail2ban_existed=false
	snapshot=$(mktemp -d /home/.kpanel-ldnmp-protection.XXXXXX) || return 1
	if [ -d /etc/fail2ban ]; then
		cp -a /etc/fail2ban "$snapshot/fail2ban"
		fail2ban_existed=true
	fi
	cp -a /home/web/nginx.conf "$snapshot/nginx.conf" 2>/dev/null || true
	cp -a /home/web/conf.d/default.conf "$snapshot/default.conf" 2>/dev/null || true
	crontab -l > "$snapshot/crontab" 2>/dev/null || true
	iptables-save > "$snapshot/iptables.rules" 2>/dev/null || true

	ldnmp_protection_action_apply "$@"
	rc=$?
	case "$action" in
		fail2ban-install|cloudflare-fail2ban)
			fail2ban-client ping >/dev/null 2>&1 || rc=1
			;;
		waf-on|waf-off)
			docker exec nginx nginx -t >/dev/null 2>&1 || rc=1
			;;
		cloudflare-shield)
			crontab -l 2>/dev/null | grep -Fq "/root/CF-Under-Attack.sh" || rc=1
			;;
	esac
	if [ "$rc" -eq 0 ]; then
		rm -rf "$snapshot"
		return 0
	fi

	kpanel_ldnmp_event rollback 85 "防护配置验证失败，正在恢复原配置"
	rm -rf /etc/fail2ban
	[ "$fail2ban_existed" = true ] && cp -a "$snapshot/fail2ban" /etc/fail2ban
	[ -f "$snapshot/nginx.conf" ] && cp -a "$snapshot/nginx.conf" /home/web/nginx.conf
	[ -f "$snapshot/default.conf" ] && cp -a "$snapshot/default.conf" /home/web/conf.d/default.conf
	if [ -s "$snapshot/crontab" ]; then crontab "$snapshot/crontab"; else crontab -r 2>/dev/null; fi
	[ -s "$snapshot/iptables.rules" ] && iptables-restore < "$snapshot/iptables.rules"
	docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1
	systemctl restart fail2ban >/dev/null 2>&1 || true
	rm -rf "$snapshot"
	return "$rc"
}

ldnmp_optimization_action() {
	local action="$1" snapshot rc=0 sysctl_existed=false
	snapshot=$(mktemp -d /home/.kpanel-ldnmp-optimize.XXXXXX) || return 1
	cp -a /home/web/nginx.conf "$snapshot/nginx.conf" 2>/dev/null || true
	docker cp php:/usr/local/etc/php/conf.d/optimized_php.ini "$snapshot/php.ini" 2>/dev/null || true
	docker cp php:/usr/local/etc/php-fpm.d/www.conf "$snapshot/php-www.conf" 2>/dev/null || true
	docker cp php74:/usr/local/etc/php/conf.d/optimized_php.ini "$snapshot/php74.ini" 2>/dev/null || true
	docker cp php74:/usr/local/etc/php-fpm.d/www.conf "$snapshot/php74-www.conf" 2>/dev/null || true
	docker cp mysql:/etc/mysql/conf.d/custom_mysql_config.cnf "$snapshot/mysql.cnf" 2>/dev/null || true
	if [ -f /etc/sysctl.d/99-kejilion-optimize.conf ]; then
		cp -a /etc/sysctl.d/99-kejilion-optimize.conf "$snapshot/sysctl.conf"
		sysctl_existed=true
	fi
	case "$1" in
		standard) ldnmp_optimization_mode standard ;;
		high) ldnmp_optimization_mode high ;;
		gzip-on) nginx_gzip on ;; gzip-off) nginx_gzip off ;;
		brotli-on) nginx_br on ;; brotli-off) nginx_br off ;;
		zstd-on) nginx_zstd on ;; zstd-off) nginx_zstd off ;;
		*) rm -rf "$snapshot"; echo "当前协议不支持该优化动作" >&2; return 2 ;;
	esac
	rc=$?
	docker exec nginx nginx -t >/dev/null 2>&1 || rc=1
	if [ "$action" = standard ] || [ "$action" = high ]; then
		local component_states
		component_states=$(docker inspect -f '{{.State.Running}}' nginx php mysql redis 2>/dev/null)
		[ "$(printf '%s\n' "$component_states" | sed '/^$/d' | wc -l)" -eq 4 ] || rc=1
		printf '%s\n' "$component_states" | grep -qv true && rc=1
	fi
	if [ "$rc" -eq 0 ]; then
		rm -rf "$snapshot"
		return 0
	fi
	kpanel_ldnmp_event rollback 85 "优化验证失败，正在恢复原配置"
	[ -f "$snapshot/nginx.conf" ] && cp -a "$snapshot/nginx.conf" /home/web/nginx.conf
	[ -f "$snapshot/php.ini" ] && docker cp "$snapshot/php.ini" php:/usr/local/etc/php/conf.d/optimized_php.ini
	[ -f "$snapshot/php-www.conf" ] && docker cp "$snapshot/php-www.conf" php:/usr/local/etc/php-fpm.d/www.conf
	[ -f "$snapshot/php74.ini" ] && docker cp "$snapshot/php74.ini" php74:/usr/local/etc/php/conf.d/optimized_php.ini
	[ -f "$snapshot/php74-www.conf" ] && docker cp "$snapshot/php74-www.conf" php74:/usr/local/etc/php-fpm.d/www.conf
	[ -f "$snapshot/mysql.cnf" ] && docker cp "$snapshot/mysql.cnf" mysql:/etc/mysql/conf.d/custom_mysql_config.cnf
	if [ "$sysctl_existed" = true ]; then
		cp -a "$snapshot/sysctl.conf" /etc/sysctl.d/99-kejilion-optimize.conf
	else
		rm -f /etc/sysctl.d/99-kejilion-optimize.conf
	fi
	sysctl --system >/dev/null 2>&1
	cd /home/web && docker compose restart >/dev/null 2>&1
	rm -rf "$snapshot"
	return "$rc"
}

ldnmp_update_action() {
	local component="$1" version="${2:-latest}" backup_before="${3:-false}" rc
	if [ "$component" = all ]; then
		ldnmp_upgrade_all "$backup_before"
		return $?
	fi
	if [ "$backup_before" = true ]; then
		kpanel_ldnmp_event update_backup 5 "正在创建更新前冷备"
		ldnmp_backup_action || return 1
	fi
	case "$component" in
		nginx) nginx_upgrade ;;
		redis) cd /home/web && docker compose pull redis && docker compose up -d --force-recreate redis ;;
		mysql)
			printf '%s' "$version" | grep -Eq '^(latest|8\.0|8\.3|8\.4|9\.0)$' || return 2
			cd /home/web || return 1; cp docker-compose.yml docker-compose.yml.kpanel-update
			sed -E -i "s#image:[[:space:]]*mysql([^[:space:]]*)#image: mysql:${version}#" docker-compose.yml
			if docker compose pull mysql && docker compose up -d --force-recreate mysql; then
				rm -f docker-compose.yml.kpanel-update
				return 0
			else
				rc=$?
			fi
			mv -f docker-compose.yml.kpanel-update docker-compose.yml
			docker compose up -d --force-recreate mysql >/dev/null 2>&1 || return 86
			return "$rc" ;;
		php)
			printf '%s' "$version" | grep -Eq '^(7\.4|8\.0|8\.1|8\.2|8\.3)$' || return 2
			cd /home/web || return 1; cp docker-compose.yml docker-compose.yml.kpanel-update
			sed -E -i "s#image:[[:space:]]*(kjlion/)?php:fpm-alpine#image: php:${version}-fpm-alpine#" docker-compose.yml
			if docker compose pull php && docker compose up -d --force-recreate php; then
				rm -f docker-compose.yml.kpanel-update
				fix_phpfpm_conf php
				return 0
			else
				rc=$?
			fi
			mv -f docker-compose.yml.kpanel-update docker-compose.yml
			docker compose up -d --force-recreate php >/dev/null 2>&1 || return 86
			return "$rc" ;;
		*) echo "不支持的更新组件" >&2; return 2 ;;
	esac
}

ldnmp_backup_action() {
	(
	set -o pipefail
	[ -d /home/web ] || return 1
	local stamp archive tmp metadata checksum verified source_bytes free_bytes running_services backup_services stopped=false status
	stamp=$(date '+%Y%m%d%H%M%S') || return 1
	archive="/home/web_${stamp}.tar.gz"
	[ ! -e "$archive" ] && [ ! -L "$archive" ] && [ ! -e "${archive}.kpanel.json" ] && [ ! -L "${archive}.kpanel.json" ] || return 1
	source_bytes=$(du -sb /home/web 2>/dev/null | awk '{print $1}') || return 1
	free_bytes=$(df -PB1 /home | awk 'NR==2 {print $4}') || return 1
	[[ "$source_bytes" =~ ^[0-9]+$ && "$free_bytes" =~ ^[0-9]+$ ]] || return 1
	[ "${source_bytes:-0}" -le $((free_bytes * 8 / 10)) ] || return 1
	umask 077
	tmp=$(mktemp /home/.ldnmp-backup.XXXXXX) || return 1
	metadata=$(mktemp /home/.ldnmp-backup-meta.XXXXXX) || { rm -f -- "$tmp"; return 1; }
	trap 'status=$?; trap - EXIT; rm -f -- "$tmp" "$metadata"; if [ "$stopped" = true ] && [ -n "$running_services" ]; then docker compose start $running_services || status=86; fi; exit "$status"' EXIT
	kpanel_ldnmp_event backup_stop 15 "正在短暂停止 LDNMP"
	cd /home/web || return 1
	running_services=$(docker compose ps --services --filter status=running | paste -sd ' ' -) || return 1
	backup_services=$running_services
	if [ -z "$backup_services" ]; then
		backup_services=$(docker compose ps --all --services | paste -sd ' ' -) || return 1
	fi
	[[ "$backup_services" =~ ^[a-zA-Z0-9_.[:space:]-]*$ ]] || return 1
	nginx_config_update check-restore-mounts /home/web /home/web all "$backup_services" || return 1
	set -f
	stopped=true
	docker compose stop || return 1
	kpanel_ldnmp_event backup_archive 45 "正在归档 /home/web"
	tar -C /home -czf "$tmp" web && gzip -t "$tmp" && chmod 600 "$tmp" || return 1
	checksum=$(sha256sum "$tmp" | awk '{print $1}') || return 1
	[[ "$checksum" =~ ^[a-f0-9]{64}$ ]] || return 1
	printf '{"format":"kejilion-ldnmp-v1","file":"%s","sha256":"%s","createdAt":"%s","scriptVersion":"%s","runningServices":"%s"}\n' \
		"$(basename "$archive")" "$checksum" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$sh_v" "$backup_services" > "$metadata" || return 1
	chmod 600 "$metadata" && mv -f -- "$tmp" "$archive" && mv -f -- "$metadata" "${archive}.kpanel.json" || return 1
	[ -s "$archive" ] && [ ! -L "$archive" ] && [ -s "${archive}.kpanel.json" ] && [ ! -L "${archive}.kpanel.json" ] || return 1
	verified=$(sha256sum "$archive" | awk '{print $1}') || return 1
	[ "$verified" = "$checksum" ] && grep -Fq "\"sha256\":\"$checksum\"" "${archive}.kpanel.json" || return 1
	kpanel_ldnmp_event backup_start 80 "正在恢复 LDNMP"
	if [ -n "$running_services" ]; then docker compose start $running_services || return 86; fi
	stopped=false
	printf 'KPANEL_LDNMP_BACKUP %s\n' "$(basename "$archive")"
	)
}

ldnmp_backup_delete_action() {
	local name archive
	name=$(basename "${1:-}")
	printf '%s' "$name" | grep -Eq '^web_[0-9]{14}\.tar\.gz$' || return 2
	archive="/home/$name"
	[ -f "$archive" ] && [ ! -L "$archive" ] || return 1
	rm -f -- "$archive" "${archive}.kpanel.json"
}

ldnmp_extract_backup() {
	python3 -I - "$1" "$2" <<'LDNMP_BACKUP'
import hashlib
import json
import os
import posixpath
import re
import shutil
import sys
import tarfile
from pathlib import Path, PurePosixPath


def extract(path, stage):
    metadata = path.with_name(path.name + '.kpanel.json')
    services = ''
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), 'rb') as data:
        if metadata.exists() or metadata.is_symlink():
            if metadata.is_symlink():
                raise ValueError('备份校验文件不能是符号链接')
            manifest = json.loads(metadata.read_text(encoding='utf-8'))
            checksum = hashlib.sha256()
            for block in iter(lambda: data.read(1024 * 1024), b''):
                checksum.update(block)
            if manifest['file'] != path.name or checksum.hexdigest() != manifest['sha256']:
                raise ValueError('备份校验失败，请重新传输备份和校验文件')
            data.seek(0)
            services = manifest.get('runningServices', '')
            if any(not re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_.-]*', name) for name in services.split()):
                raise ValueError('备份中的服务列表无效')
        with tarfile.open(fileobj=data, mode='r:gz') as backup:
            members = {}
            total = 0
            budget = shutil.disk_usage(stage).free * 8 // 10
            for member in backup:
                name = PurePosixPath(member.name)
                if not name.parts or name.parts[0] != 'web' or '..' in name.parts or name in members:
                    raise ValueError('备份包含无效或重复路径')
                if member.issym():
                    if str(name) in {'web/mysql/mysql.sock', 'web/mysql/mysqlx.sock'} and re.fullmatch(
                            r'/(?:var/)?run/mysqld/(?:mysql|mysqld|mysqlx)\.sock', member.linkname):
                        continue  # The database recreates its runtime socket.
                    if member.linkname.startswith('/home/web/'):
                        member.linkname = posixpath.relpath(member.linkname[len('/home/'):], str(name.parent))
                    target = PurePosixPath(posixpath.normpath(str(name.parent / member.linkname)))
                    if not target.parts or target.parts[0] != 'web':
                        raise ValueError('备份的符号链接指向站点数据目录之外')
                elif not (member.isdir() or member.isreg() or member.islnk()):
                    raise ValueError('备份包含不支持的特殊文件')
                member.mode &= 0o777
                members[name] = member
                total += member.size
                if len(members) > 200000 or total > budget:
                    raise ValueError('备份文件数量或解压空间超出上限')
            for name, member in members.items():
                if any(parent in members and not members[parent].isdir() for parent in name.parents):
                    raise ValueError('备份路径经过链接或文件')
                if member.islnk():
                    target = members.get(PurePosixPath(member.linkname))
                    if target is None or not target.isreg():
                        raise ValueError('备份硬链接没有对应的普通文件')
            for name in ('docker-compose.yml', 'nginx.conf'):
                entry = members.get(PurePosixPath('web') / name)
                if entry is None or not entry.isreg():
                    raise ValueError('备份缺少站点配置文件: ' + name)
            # Keep archived ownership across Python versions after validating all member paths and links.
            options = {'filter': tarfile.fully_trusted_filter} if hasattr(tarfile, 'fully_trusted_filter') else {}
            backup.extractall(stage, members=members.values(), numeric_owner=True, **options)
    print(services)


try:
    extract(Path(sys.argv[1]), Path(sys.argv[2]))
except (OSError, ValueError, KeyError, TypeError, AttributeError, EOFError, tarfile.TarError) as error:
    sys.exit('无法还原备份: ' + str(error))
LDNMP_BACKUP
}

ldnmp_restore_action() {
	(
	local name="${1:-}" profile="${2:-}" archive stage rollback="" imported available selected old_services keep_stage=false
	local -a services previous
	name=${name#/home/}
	printf '%s' "$name" | grep -Eq '^web_[0-9]{14}\.tar\.gz$' || { echo "备份文件名无效" >&2; return 2; }
	[ -z "$profile" ] || [ "$profile" = nginx ] || { echo "不支持的还原形态" >&2; return 2; }
	archive="/home/$name"
	[ -f "$archive" ] && [ ! -L "$archive" ] || { echo "找不到可用备份: $archive" >&2; return 1; }
	[ ! -L /home/web ] && { [ ! -e /home/web ] || [ -d /home/web ]; } || return 1
	if [ -d /home/web ] && { mountpoint -q /home/web || [ "$(stat -c %d /home/web)" != "$(stat -c %d /home)" ]; }; then
		echo "站点目录是独立挂载点，无法安全切换，请先调整挂载后重试。" >&2
		return 1
	fi
	umask 077
	stage=$(mktemp -d /home/.kpanel-ldnmp-restore.XXXXXX) || return 1
	trap 'if [ "$keep_stage" = false ]; then rm -rf -- "$stage"; fi' EXIT
	kpanel_ldnmp_event restore_scan 15 "正在校验备份并解压到暂存目录"
	selected=$(ldnmp_extract_backup "$archive" "$stage") || return 1
	if [ "$profile" = nginx ]; then selected=nginx; fi
	if [ -e "$stage/web/backups/nginx-update" ]; then
		imported=$(mktemp -d "$stage/web/backups/nginx-update-import.XXXXXX") || return 1
		mv -- "$stage/web/backups/nginx-update" "$imported/" || return 1
	fi
	docker compose -f "$stage/web/docker-compose.yml" config -q || return 1
	available=$(docker compose --project-directory "$stage/web" config --services) || return 1
	if [ -n "$selected" ]; then
		read -r -a services <<< "$selected"
	else
		mapfile -t services <<< "$available"
	fi
	for name in "${services[@]}"; do
		grep -Fxq -- "$name" <<< "$available" || { echo "备份缺少服务: $name" >&2; return 1; }
	done
	printf '%s\n' "${services[@]}" | grep -Fxq nginx || { echo "备份缺少 Nginx 服务" >&2; return 1; }
	nginx_config_update check-restore-mounts "$stage/web" "$stage/web" all "${services[*]}" || return 1

	kpanel_ldnmp_event restore_switch 60 "正在切换站点数据，保留当前环境以便恢复"
	if [ -d /home/web ]; then
		cd /home/web || return 1
		old_services=$(docker compose ps --services --filter status=running) || return 1
		previous=()
		if [ -n "$old_services" ]; then mapfile -t previous <<< "$old_services"; fi
		rollback=$(mktemp -d /home/.kpanel-ldnmp-rollback.XXXXXX) || return 1
		# 旧站点仍在运行时清理其封禁，失败则保留原服务和所有权记录。
		web_ban_remove || { rmdir -- "$rollback"; return 1; }
		keep_stage=true
		echo "原环境恢复位置: $rollback/web"
		if ! docker compose down || ! mv -- /home/web "$rollback/web"; then
			if [ "${#previous[@]}" -gt 0 ]; then docker compose up -d --no-deps -- "${previous[@]}" || return 86; fi
			rmdir -- "$rollback"
			keep_stage=false
			return 1
		fi
	fi
	keep_stage=true
	if ! mv -- "$stage/web" /home/web; then
		if [ -n "$rollback" ]; then
			mv -- "$rollback/web" /home/web || return 86
			cd /home/web || return 86
			if [ "${#previous[@]}" -gt 0 ]; then docker compose up -d --no-deps -- "${previous[@]}" || return 86; fi
		fi
		return 1
	fi

	cd /home/web || return 86
	if docker compose up -d --no-deps -- "${services[@]}" &&
		nginx_config_update verify-restored /home/web /home/web all "${services[*]}"; then
		keep_stage=false
		echo "所选站点服务已通过还原检查。"
		if [ -n "$rollback" ]; then echo "还原前的站点数据保留在 $rollback/web"; fi
		return 0
	fi
	echo "还原后的服务未通过检查，正在恢复原环境；候选数据保留在 $stage" >&2
	docker compose down || return 86
	cd /home || return 86
	mv -- /home/web "$stage/failed-web" || return 86
	if [ -n "$rollback" ]; then
		mv -- "$rollback/web" /home/web || return 86
		cd /home/web || return 86
		if [ "${#previous[@]}" -gt 0 ]; then docker compose up -d --no-deps -- "${previous[@]}" || return 86; fi
	fi
	return 1
	)
}

ldnmp_uninstall_action() {
	if [ "${1:-false}" = true ]; then ldnmp_backup_action || return $?; fi
	web_ban_remove || return $?
	if [ -d /home/web ]; then
		cd /home/web || return 1
		docker compose down --rmi all || return 1
		if [ -f docker-compose.phpmyadmin.yml ]; then
			docker compose -f docker-compose.phpmyadmin.yml down --rmi all >/dev/null 2>&1 || return 1
		fi
	fi
	shared_waf_remove_rotation || return $?
	[ ! -d /home/web ] || rm -rf /home/web
}

kpanel_ldnmp_run() {
	local action="$1" function_name="$2"; shift 2
	mkdir -p /run/lock
	local lock_fd rc
	exec {lock_fd}>/run/lock/kejilion-web-environment.lock
	if ! flock -n "$lock_fd"; then
		kpanel_ldnmp_result failed "$action" "已有网站或 LDNMP 环境任务正在执行"
		exec {lock_fd}>&-
		return 75
	fi
	kpanel_ldnmp_event start 1 "LDNMP 环境任务已启动"
	if "$function_name" "$@"; then
		kpanel_ldnmp_event complete 100 "LDNMP 环境任务已完成"
		kpanel_ldnmp_result succeeded "$action" "任务执行成功"
		rc=0
	else
		rc=$?
		kpanel_ldnmp_event failed 100 "LDNMP 环境任务执行失败"
		if [ "$rc" -eq 86 ]; then
			kpanel_ldnmp_result needs_attention "$action" "任务失败且无法确认安全回滚，需要人工处理"
		else
			kpanel_ldnmp_result failed "$action" "任务执行失败"
		fi
	fi
	flock -u "$lock_fd"
	exec {lock_fd}>&-
	return "$rc"
}

ldnmp_backup_menu() {
	local KJ_LDNMP_MENU=1 output rc=0 name archive choice remote remote_hash expected
	echo "正在备份站点和数据库，服务会短暂停止。"
	output=$(kpanel_ldnmp_run backup ldnmp_backup_action) || rc=$?
	if [ "$rc" -ne 0 ]; then printf '%s\n' "$output"; return "$rc"; fi
	name=$(sed -n 's/^KPANEL_LDNMP_BACKUP //p' <<< "$output")
	[[ "$name" =~ ^web_[0-9]{14}\.tar\.gz$ ]] || return 1
	archive="/home/$name"
	echo "备份已创建: $archive"
	read -r -p "传送这份备份到远程服务器以迁移站点？(y/N): " choice || return 0
	[[ "$choice" == [Yy] ]] || return 0
	kj_ssh_read_host_port "请输入远端服务器地址: " "目标服务器 SSH 端口 [默认22]: " 22
	remote=$KJ_SSH_HOST
	[[ "$remote" != *:* ]] || remote="[$remote]"
	scp -p -P "$KJ_SSH_PORT" -- "$archive" "$archive.kpanel.json" "root@$remote:/home/" || return 1
	expected=$(sha256sum -- "$archive") || return 1
	remote_hash=$(ssh -p "$KJ_SSH_PORT" "root@$KJ_SSH_HOST" "sha256sum -- '/home/$name'") || return 1
	[ "${expected%% *}" = "${remote_hash%% *}" ] || { echo "目标服务器的备份校验失败" >&2; return 1; }
	echo "传输和校验完成。请在目标服务器的「还原全站数据」选择 $name。"
}

ldnmp_restore_menu() {
	local KJ_LDNMP_MENU=1 name choice profile=""
	local -a backups
	mapfile -t backups < <(find /home -maxdepth 1 -type f -regextype posix-extended \
		-regex '.*/web_[0-9]{14}\.tar\.gz' -printf '%f\n' | sort -r)
	[ "${#backups[@]}" -gt 0 ] || { echo "没有找到可还原的站点备份。" >&2; return 1; }
	printf '%s\n' "${backups[@]}"
	read -r -p "输入备份文件名，回车选最新，输入 0 取消: " name || return 130
	[ "$name" != 0 ] || return 130
	name=${name:-${backups[0]}}
	name=${name#/home/}
	printf '%s\n' "${backups[@]}" | grep -Fxq -- "$name" || { echo "找不到所选站点备份。" >&2; return 1; }
	if ! grep -Eq '"runningServices"[[:space:]]*:[[:space:]]*"[^"]+"' "/home/$name.kpanel.json" 2>/dev/null; then
		echo "这份备份没有记录原环境运行的服务。"
		read -r -p "仅启动 Nginx？(y/N，默认按备份的 Compose 启动): " choice || return 130
		if [[ "$choice" == [Yy] ]]; then profile=nginx; fi
	fi
	echo "将使用 $name 还原站点数据。已有环境会暂停并保留恢复副本。"
	read -r -p "确认使用可信备份并继续？(y/N): " choice || return 130
	[[ "$choice" == [Yy] ]] || return 130
	if [ ! -d /home/web ]; then
		install_dependency && install_docker && install_certbot || return 1
	fi
	nginx_install_update_dependencies || return $?
	kpanel_ldnmp_run restore ldnmp_restore_action "$name" "$profile"
}

ldnmp_environment_menu() {
	while true; do
		clear
		echo "LDNMP 环境管理"
		echo "------------------------"
		echo "1. 查看环境状态"
		echo "2. 安装完整 LDNMP"
		echo "3. 仅安装 Nginx"
		echo "4. 防护管理"
		echo "5. 优化管理"
		echo "6. 更新环境"
		echo "7. 创建冷备"
		echo "8. 还原备份"
		echo "9. 卸载环境"
		echo "0. 返回"
		echo "------------------------"
		read -e -p "请输入你的选择: " choice
		local action_rc=0 KJ_LDNMP_MENU=1
		case "$choice" in
			1)
				ldnmp_tato
				docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}' 2>/dev/null
				;;
			2) kpanel_ldnmp_run install ldnmp_environment_install full || action_rc=$? ;;
			3) kpanel_ldnmp_run install ldnmp_environment_install nginx || action_rc=$? ;;
			4) web_security ;;
			5) web_optimization ;;
			6)
				read -e -p "更新组件 (nginx/mysql/php/redis/all): " component
				read -e -p "目标版本（默认 latest）: " version
				kpanel_ldnmp_run update ldnmp_update_action "$component" "${version:-latest}" false || action_rc=$?
				;;
			7) ldnmp_backup_menu || action_rc=$? ;;
			8) ldnmp_restore_menu || action_rc=$? ;;
			9)
				read -e -p "输入 DELETE 确认卸载 LDNMP 环境: " confirmation
				[ "$confirmation" = DELETE ] && ldnmp_uninstall_action true
				;;
			0) return 0 ;;
			*) echo "无效的输入" ;;
		esac
		break_end "$action_rc"
	done
}

kpanel_ldnmp_dispatch() {
	local command="${1:-}"; shift || true
	if [ -z "$command" ] && [ "${KJ_LDNMP_NONINTERACTIVE:-0}" != "1" ] &&
		[ "${KJ_LDNMP_PROTOCOL:-0}" != "1" ]; then
		ldnmp_environment_menu
		return
	fi
	printf 'KPANEL_LDNMP_PROTOCOL 1\n'
	case "$command" in
		status) ldnmp_environment_status ;;
		catalog) ldnmp_environment_catalog ;;
		install) kpanel_ldnmp_run install ldnmp_environment_install "$@" ;;
		protect) kpanel_ldnmp_run protect ldnmp_protection_action "$@" ;;
		optimize) kpanel_ldnmp_run optimize ldnmp_optimization_action "$@" ;;
		update) kpanel_ldnmp_run update ldnmp_update_action "$@" ;;
		backup)
			if [ "${1:-create}" = delete ]; then
				shift
				kpanel_ldnmp_run backup.delete ldnmp_backup_delete_action "$@"
			else
				kpanel_ldnmp_run backup.create ldnmp_backup_action "$@"
			fi
			;;
		restore) kpanel_ldnmp_run restore ldnmp_restore_action "$@" ;;
		uninstall) kpanel_ldnmp_run uninstall ldnmp_uninstall_action "$@" ;;
		*) echo "不支持的 LDNMP 环境命令" >&2; return 2 ;;
	esac
}

ldnmp_fastadmin() (
	local webname="FastAdmin 后台开发框架" stage="" published=0
	local version="1.6.8.20261019"
	local package_sha256="457bbe56d5a37d69a2e1371bea09bef8ce88e2dd11516da930ea442d70ae906f"
	add_yuming || return 1
	[[ "$yuming" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || return 64
	local site_root="/home/web/html/$yuming" conf="/home/web/conf.d/$yuming.conf"
	if [ -e "$site_root" ] || [ -L "$site_root" ] || [ -e "$conf" ] || [ -L "$conf" ]; then
		echo "域名已存在，拒绝覆盖现有产物" >&2
		return 1
	fi
	ldnmp_install_status || return 1
	echo "KPANEL_PROGRESS 15 正在检查 FastAdmin 的 PHP74 环境"
	docker exec php74 php -r '
		if (PHP_MAJOR_VERSION !== 7 || PHP_MINOR_VERSION !== 4) { exit(1); }
		foreach (["json", "curl", "pdo_mysql", "bcmath", "mbstring", "gd", "zip", "dom", "fileinfo"] as $ext) {
			if (!extension_loaded($ext)) { fwrite(STDERR, "Missing extension: " . $ext . PHP_EOL); exit(1); }
		}
	' || { echo "PHP74 容器未就绪或缺少必要扩展" >&2; return 1; }
	stage=$(mktemp -d /home/web/.fastadmin.XXXXXX) || return 1
	trap 'rm -rf -- "$stage"' EXIT
	echo "KPANEL_PROGRESS 30 正在下载并校验 FastAdmin 官方完整包"
	curl -fL --retry 2 --connect-timeout 15 --max-time 300 \
		-A 'Mozilla/5.0' -e 'https://www.fastadmin.net/download.html' \
		"https://www.fastadmin.net/download/full.html?version=$version" -o "$stage/package.zip" || return 1
	printf '%s  %s\n' "$package_sha256" "$stage/package.zip" | sha256sum -c - || return 1
	unzip -q "$stage/package.zip" -d "$stage/site" || return 1
	local required
	for required in public/index.php public/install.php thinkphp/base.php vendor/autoload.php application/database.php; do
		[ -f "$stage/site/$required" ] || { echo "FastAdmin 完整包缺少 $required" >&2; return 1; }
	done
	[ -d "$stage/site/public/assets/libs" ] || return 1
	# The shared PHP74 policy disables parse_ini_file. Keep that policy and use
	# equivalent INI string parsing in this pinned application's two loaders.
	sed -i 's/parse_ini_file(\(.*\), true)/parse_ini_string(file_get_contents(\1), true)/' \
		"$stage/site/thinkphp/base.php" "$stage/site/thinkphp/library/think/config/driver/Ini.php" || return 1
	grep -Fq 'parse_ini_string(file_get_contents(' "$stage/site/thinkphp/base.php" &&
		grep -Fq 'parse_ini_string(file_get_contents(' "$stage/site/thinkphp/library/think/config/driver/Ini.php" || return 1
	wget -q -O "$stage/site.conf" "${gh_proxy}raw.githubusercontent.com/kejilion/nginx/c830bf34ae6da8e183b4892860fbce30ea6dc651/fastadmin.com.conf" || return 1
	printf '%s  %s\n' "986b57db53211332331c1c0022e7894546c8e8d3a1e4baeef5f2c95f01c23f46" "$stage/site.conf" | sha256sum -c - || return 1
	grep -Fq 'fastcgi_pass unix:/run/php74/php-fpm.sock;' "$stage/site.conf" &&
		grep -Fq 'root /var/www/html/yuming.com/public;' "$stage/site.conf" || return 1
	sed -i "s/yuming.com/$yuming/g" "$stage/site.conf" || return 1
	install_ssltls || return 1
	certs_status || return 1
	add_db || return 1
	echo "KPANEL_PROGRESS 65 正在配置 FastAdmin PHP74 站点"
	# Move the verified package only after all downloads have succeeded.
	mv -T -- "$stage/site" "$site_root" || return 1
	normalize_ldnmp_site_permissions "$yuming" || return 1
	docker exec php74 chown -R www-data:www-data "/var/www/html/$yuming" || return 1
	kpanel_web_prepare_config || return 1
	mv -- "$stage/site.conf" "${KJ_WEB_STAGED_CONFIG:-$conf}" || return 1
	published=1
	trap 'if [ "$published" = 1 ]; then
		if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ]; then
			echo "FastAdmin 站点启用失败；已保留配置、源码和数据库，请检查站点状态。" >&2
		else
			rm -f -- "$conf"
			docker exec nginx nginx -t >/dev/null 2>&1 && docker exec nginx nginx -s reload >/dev/null 2>&1 || true
			echo "FastAdmin 站点启用失败；已撤回配置，源码和数据库保留供检查。" >&2
		fi
	fi
	rm -rf -- "$stage"' EXIT
	nginx_http_on || return 1
	docker exec nginx nginx -t && kpanel_web_reload_site || return 1
	published=0
	echo "KPANEL_PROGRESS 90 FastAdmin 站点已就绪，请打开安装页面完成初始化"
	local scheme=https suffix=""
	if kpanel_web_http_mode; then scheme=http; suffix=":$KJ_WEB_HTTP_PORT"; fi
	echo "安装地址: $scheme://$yuming$suffix/install.php"
	echo "数据库地址: mysql"
	echo "数据库端口: 3306"
	echo "数据库名: $dbname"
	echo "用户名: $dbuse"
	echo "密码: $dbusepasswd"
	echo "表前缀: fa_"
	echo "请在安装页面设置管理员账号；安装成功后保存随机生成的后台入口。"
)

linux_ldnmp() {
  while true; do

	if [ "${KJ_WEB_NONINTERACTIVE:-0}" != "1" ]; then
	clear
	# send_stats "LDNMP建站"
	echo -e "${gl_huang}LDNMP建站"
	ldnmp_tato
	echo -e "${gl_huang}------------------------"
	echo -e "${gl_huang}1.   ${gl_bai}安装LDNMP环境 ${gl_huang}★${gl_bai}                   ${gl_huang}2.   ${gl_bai}安装WordPress ${gl_huang}★${gl_bai}"
	echo -e "${gl_huang}3.   ${gl_bai}安装Discuz论坛                    ${gl_huang}4.   ${gl_bai}安装可道云桌面"
	echo -e "${gl_huang}5.   ${gl_bai}安装苹果CMS影视站                 ${gl_huang}6.   ${gl_bai}安装独角数发卡网"
	echo -e "${gl_huang}7.   ${gl_bai}安装flarum论坛网站                ${gl_huang}8.   ${gl_bai}安装typecho轻量博客网站"
	echo -e "${gl_huang}9.   ${gl_bai}安装LinkStack共享链接平台         ${gl_huang}20.  ${gl_bai}自定义动态站点"
	echo -e "${gl_huang}10.  ${gl_bai}安装FastAdmin后台框架（PHP7.4）"
	echo -e "${gl_huang}------------------------"
	echo -e "${gl_huang}21.  ${gl_bai}仅安装nginx ${gl_huang}★${gl_bai}                     ${gl_huang}22.  ${gl_bai}站点重定向"
	echo -e "${gl_huang}23.  ${gl_bai}站点反向代理-IP+端口 ${gl_huang}★${gl_bai}            ${gl_huang}24.  ${gl_bai}站点反向代理-域名"
	echo -e "${gl_huang}25.  ${gl_bai}安装Bitwarden密码管理平台         ${gl_huang}26.  ${gl_bai}安装Halo博客网站"
	echo -e "${gl_huang}27.  ${gl_bai}安装AI绘画提示词生成器            ${gl_huang}28.  ${gl_bai}站点反向代理-负载均衡"
	echo -e "${gl_huang}29.  ${gl_bai}Stream四层代理转发                ${gl_huang}30.  ${gl_bai}自定义静态站点"
	echo -e "${gl_huang}------------------------"
	echo -e "${gl_huang}31.  ${gl_bai}站点数据管理 ${gl_huang}★${gl_bai}                    ${gl_huang}32.  ${gl_bai}备份全站数据"
	echo -e "${gl_huang}33.  ${gl_bai}定时远程备份                      ${gl_huang}34.  ${gl_bai}还原全站数据"
	echo -e "${gl_huang}------------------------"
	echo -e "${gl_huang}35.  ${gl_bai}防护LDNMP环境                     ${gl_huang}36.  ${gl_bai}优化LDNMP环境"
	echo -e "${gl_huang}37.  ${gl_bai}更新LDNMP环境                     ${gl_huang}38.  ${gl_bai}卸载LDNMP环境"
	echo -e "${gl_huang}------------------------"
	echo -e "${gl_huang}0.   ${gl_bai}返回主菜单"
	echo -e "${gl_huang}------------------------${gl_bai}"
	fi
	if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ]; then
		sub_choice="${KJ_WEB_RECIPE:-}"
		case "$sub_choice" in
			2|3|4|5|6|7|8|9|10|20|22|23|24|25|26|27|28|30) ;;
			*)
				echo "KPANEL_PROGRESS 100 不支持的 KJ_WEB_RECIPE"
				return 1
				;;
		esac
		if [ -z "${KJ_WEB_DOMAIN:-}" ] || [ ${#KJ_WEB_DOMAIN} -gt 253 ] ||
			! printf '%s' "$KJ_WEB_DOMAIN" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$'; then
			echo "KPANEL_PROGRESS 100 KJ_WEB_DOMAIN 不是有效的域名"
			return 1
		fi
		if [ -e "/home/web/conf.d/${KJ_WEB_DOMAIN}.conf" ] ||
			[ -e "/home/web/html/${KJ_WEB_DOMAIN}" ]; then
			echo "KPANEL_PROGRESS 100 域名已存在，拒绝覆盖现有产物"
			return 1
		fi
		if [ "$sub_choice" = "23" ]; then
			if [ -z "${KJ_WEB_PROXY_HOST:-}" ] ||
				! printf '%s' "$KJ_WEB_PROXY_HOST" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$'; then
				echo "KPANEL_PROGRESS 100 KJ_WEB_PROXY_HOST 不是有效的 IP 或主机名"
				return 1
			fi
			if ! printf '%s' "${KJ_WEB_PROXY_PORT:-}" | grep -Eq '^[0-9]{1,5}$' ||
				[ "$KJ_WEB_PROXY_PORT" -lt 1 ] || [ "$KJ_WEB_PROXY_PORT" -gt 65535 ]; then
				echo "KPANEL_PROGRESS 100 KJ_WEB_PROXY_PORT 不是有效端口"
				return 1
			fi
		fi
		echo "KPANEL_PROGRESS 5 正在启动 kejilion.sh 原生一键建站流程"
	else
		read -e -p "请输入你的选择: " sub_choice
	fi


	case $sub_choice in
	  1)
	  ldnmp_install_status_one
	  ldnmp_install_all
		;;
	  2)
	  ldnmp_wp "${KJ_WEB_DOMAIN:-}"
		;;
	  10)
	  ldnmp_fastadmin || return $?
		;;

	  3)
	  clear
	  # Discuz论坛
	  webname="Discuz论坛"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status


	  install_ssltls
	  certs_status
	  add_db


	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/discuz.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  LATEST_URL=$(curl -s https://api.gitee.com/api/v5/repos/Discuz/DiscuzX/releases/latest | grep -o 'https://[^"]*Discuz_X[^"]*SC_UTF8[^"]*\.zip' | head -n 1)
	  wget -O latest.zip ${LATEST_URL}
	  unzip -q latest.zip
	  mv upload/* .
	  rm -rf upload readme readme.html utility.html LICENSE qqqun.png
	  rm latest.zip

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "表前缀: discuz_"


		;;

	  4)
	  clear
	  # 可道云桌面
	  webname="可道云桌面"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status

	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/kdy.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  LATEST_VERSION=$(curl -s https://api.github.com/repos/kalcaddle/kodbox/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
	  wget -O latest.zip ${gh_proxy}github.com/kalcaddle/kodbox/archive/refs/tags/${LATEST_VERSION}.zip
	  unzip -o latest.zip
	  rm latest.zip
	  mv /home/web/html/$yuming/kodbox* /home/web/html/$yuming/kodbox
	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }

	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "数据库名: $dbname"
	  echo "redis主机: redis"

		;;

	  5)
	  clear
	  # 苹果CMS
	  webname="苹果CMS"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status



	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/maccms.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  # wget ${gh_proxy}github.com/magicblack/maccms_down/raw/master/maccms10.zip && unzip maccms10.zip && rm maccms10.zip
	  wget ${gh_proxy}github.com/magicblack/maccms_down/raw/master/maccms10.zip && unzip maccms10.zip && mv maccms10-*/* . && rm -r maccms10-* && rm maccms10.zip
	  cd /home/web/html/$yuming/template/ && wget ${gh_proxy}github.com/kejilion/Website_source_code/raw/main/DYXS2.zip && unzip DYXS2.zip && rm /home/web/html/$yuming/template/DYXS2.zip
	  cp /home/web/html/$yuming/template/DYXS2/asset/admin/Dyxs2.php /home/web/html/$yuming/application/admin/controller
	  cp /home/web/html/$yuming/template/DYXS2/asset/admin/dycms.html /home/web/html/$yuming/application/admin/view/system
	  mv /home/web/html/$yuming/admin.php /home/web/html/$yuming/vip.php && wget -O /home/web/html/$yuming/application/extra/maccms.php ${gh_proxy}raw.githubusercontent.com/kejilion/Website_source_code/main/maccms.php

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "数据库端口: 3306"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "数据库前缀: mac_"
	  echo "------------------------"
	  echo "安装成功后登录后台地址"
	  echo "https://$yuming/vip.php"

		;;

	  6)
	  clear
	  # 独脚数卡
	  webname="独脚数卡"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status



	  install_ssltls
	  certs_status
	  add_db


	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/dujiaoka.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  wget ${gh_proxy}github.com/assimon/dujiaoka/releases/download/2.0.6/2.0.6-antibody.tar.gz && tar -zxvf 2.0.6-antibody.tar.gz && rm 2.0.6-antibody.tar.gz

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "数据库端口: 3306"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo ""
	  echo "redis地址: redis"
	  echo "redis密码: 默认不填写"
	  echo "redis端口: 6379"
	  echo ""
	  echo "网站url: https://$yuming"
	  echo "后台登录路径: /admin"
	  echo "------------------------"
	  echo "用户名: admin"
	  echo "密码: admin"
	  echo "------------------------"
	  echo "登录时右上角如果出现红色error0请使用如下命令: "
	  echo "我也很气愤独角数卡为啥这么麻烦，会有这样的问题！"
	  echo "sed -i 's/ADMIN_HTTPS=false/ADMIN_HTTPS=true/g' /home/web/html/$yuming/dujiaoka/.env"

		;;

	  7)
	  clear
	  # flarum论坛
	  webname="flarum论坛"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status



	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/flarum.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"


	  nginx_http_on || return 1

	  docker exec php rm -f /usr/local/etc/php/conf.d/optimized_php.ini

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming

	  docker exec php sh -c "php -r \"copy('https://getcomposer.org/installer', 'composer-setup.php');\""
	  docker exec php sh -c "php composer-setup.php"
	  docker exec php sh -c "php -r \"unlink('composer-setup.php');\""
	  docker exec php sh -c "mv composer.phar /usr/local/bin/composer"

	  docker exec php composer create-project flarum/flarum /var/www/html/$yuming
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require flarum-lang/chinese-simplified"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require flarum/extension-manager:*"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/polls"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/sitemap"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/oauth"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/best-answer:*"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/upload"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/gamification"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require fof/byobu:*"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require v17development/flarum-seo"
	  docker exec php sh -c "cd /var/www/html/$yuming && composer require clarkwinkelmann/flarum-ext-emojionearea"


	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "表前缀: flarum_"
	  echo "管理员信息自行设置"

		;;

	  8)
	  clear
	  # typecho
	  webname="typecho"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status




	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/typecho.com.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  wget -O latest.zip ${gh_proxy}github.com/typecho/typecho/releases/latest/download/typecho.zip
	  unzip latest.zip
	  rm latest.zip

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  clear
	  ldnmp_web_on
	  echo "数据库前缀: typecho_"
	  echo "数据库地址: mysql"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "数据库名: $dbname"

		;;


	  9)
	  clear
	  # LinkStack
	  webname="LinkStack"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status


	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/refs/heads/main/index_php.conf
	  sed -i "s|/var/www/html/yuming.com/|/var/www/html/yuming.com/linkstack|g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
	  sed -i "s|yuming.com|$yuming|g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming
	  wget -O latest.zip ${gh_proxy}github.com/linkstackorg/linkstack/releases/latest/download/linkstack.zip
	  unzip latest.zip
	  rm latest.zip

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }


	  clear
	  ldnmp_web_on
	  echo "数据库地址: mysql"
	  echo "数据库端口: 3306"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
		;;

	  20)
	  clear
	  webname="PHP动态站点"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  ldnmp_install_status

	  install_ssltls
	  certs_status
	  add_db

	  wget -O /home/web/conf.d/map.conf ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/map.conf
	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/index_php.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming

	  clear
	  echo -e "[${gl_huang}1/6${gl_bai}] 上传PHP源码"
	  echo "-------------"
	  echo "目前只允许上传zip格式的源码包，请将源码包放到/home/web/html/${yuming}目录下"
	  read -e -p "也可以输入下载链接，远程下载源码包，直接回车将跳过远程下载： " url_download

	  if [ -n "$url_download" ]; then
		  wget "$url_download"
	  fi

	  unzip $(ls -t *.zip | head -n 1)
	  rm -f $(ls -t *.zip | head -n 1)

	  clear
	  echo -e "[${gl_huang}2/6${gl_bai}] index.php所在路径"
	  echo "-------------"
	  # find "$(realpath .)" -name "index.php" -print
	  find "$(realpath .)" -name "index.php" -print | xargs -I {} dirname {}

	  read -e -p "请输入index.php的路径，类似（/home/web/html/$yuming/wordpress/）： " index_lujing

	  sed -i "s#root /var/www/html/$yuming/#root $index_lujing#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
	  sed -i "s#/home/web/#/var/www/#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  clear
	  echo -e "[${gl_huang}3/6${gl_bai}] 请选择PHP版本"
	  echo "-------------"
	  read -e -p "1. php最新版 | 2. php7.4 : " pho_v
	  case "$pho_v" in
		1)
		  sed -i "s#php:9000#php:9000#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
		  local PHP_Version="php"
		  ;;
		2)
		  sed -i "s#php:9000#php74:9000#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
		  local PHP_Version="php74"
		  ;;
		*)
		  echo "无效的选择，请重新输入。"
		  ;;
	  esac


	  clear
	  echo -e "[${gl_huang}4/6${gl_bai}] 安装指定扩展"
	  echo "-------------"
	  echo "已经安装的扩展"
	  docker exec php php -m

	  read -e -p "$(echo -e "输入需要安装的扩展名称，如 ${gl_huang}SourceGuardian imap ftp${gl_bai} 等等。直接回车将跳过安装 ： ")" php_extensions
	  if [ -n "$php_extensions" ]; then
		  docker exec $PHP_Version install-php-extensions $php_extensions
	  fi


	  clear
	  echo -e "[${gl_huang}5/6${gl_bai}] 编辑站点配置"
	  echo "-------------"
	  echo "按任意键继续，可以详细设置站点配置，如伪静态等内容"
	  read -n 1 -s -r -p ""
	  install nano
	  nano "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"


	  clear
	  echo -e "[${gl_huang}6/6${gl_bai}] 数据库管理"
	  echo "-------------"
	  read -e -p "1. 我搭建新站        2. 我搭建老站有数据库备份： " use_db
	  case $use_db in
		  1)
			  echo
			  ;;
		  2)
			  echo "数据库备份必须是.gz结尾的压缩包。请放到/home/目录下，支持宝塔/1panel备份数据导入。"
			  read -e -p "也可以输入下载链接，远程下载备份数据，直接回车将跳过远程下载： " url_download_db

			  cd /home/
			  if [ -n "$url_download_db" ]; then
				  wget "$url_download_db"
			  fi
			  gunzip $(ls -t *.gz | head -n 1)
			  latest_sql=$(ls -t *.sql | head -n 1)
			  dbrootpasswd=$(grep -oP 'MYSQL_ROOT_PASSWORD:\s*\K.*' /home/web/docker-compose.yml | tr -d '[:space:]')
			  docker exec -i mysql mysql -u root -p"$dbrootpasswd" $dbname < "/home/$latest_sql"
			  echo "数据库导入的表数据"
			  docker exec -i mysql mysql -u root -p"$dbrootpasswd" -e "USE $dbname; SHOW TABLES;"
			  rm -f *.sql
			  echo "数据库导入完成"
			  ;;
		  *)
			  echo
			  ;;
	  esac

	  docker exec php rm -f /usr/local/etc/php/conf.d/optimized_php.ini

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  restart_ldnmp || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }
	  ldnmp_web_on
	  prefix="web$(shuf -i 10-99 -n 1)_"
	  echo "数据库地址: mysql"
	  echo "数据库名: $dbname"
	  echo "用户名: $dbuse"
	  echo "密码: $dbusepasswd"
	  echo "表前缀: $prefix"
	  echo "管理员登录信息自行设置"

		;;


	  21)
	  local nginx_install_rc=0 KJ_LDNMP_MENU=1
	  kpanel_ldnmp_run install ldnmp_environment_install nginx || nginx_install_rc=$?
	  break_end "$nginx_install_rc"
	  continue
		;;

	  22)
	  clear
	  webname="站点重定向"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming || return 1
	  reverseproxy="${KJ_WEB_REDIRECT_TARGET:-}"
	  if [ -z "$reverseproxy" ]; then
		read -e -p "请输入跳转域名: " reverseproxy || return 1
	  fi
	  nginx_install_status || return 1



	  if ! install_ssltls; then
		# Preserve the script's retry/import dialog after issuance failure. A
		# failure with an available pair (for example nginx start) must stop.
		if kpanel_web_certificate_available; then return 1; fi
	  fi
	  certs_status || return 1
	  if ! kpanel_web_http_mode; then kpanel_web_certificate_available || return 1; fi


	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/rewrite.conf || return 1
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return 1
	  sed -i "s/baidu.com/$reverseproxy/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" || return 1

	  nginx_http_on || return 1

	  docker exec nginx nginx -t || return 1
	  docker exec nginx nginx -s reload || return 1

	  nginx_web_on


		;;

	  23)
	  ldnmp_Proxy "${KJ_WEB_DOMAIN:-}" "${KJ_WEB_PROXY_HOST:-}" "${KJ_WEB_PROXY_PORT:-}" || return $?
	  find_container_by_host_port "$port"
	  if [ -z "$docker_name" ]; then
		close_port "$port"
		echo "已阻止IP+端口访问该服务"
	  else
	  	ip_address
		close_port "$port"
		block_container_port "$docker_name" "$ipv4_address" || return 1
	  fi

		;;

	  24)
	  clear
	  webname="反向代理-域名"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  echo -e "域名格式: ${gl_huang}google.com${gl_bai}"
	  read -e -p "请输入你的反代域名: " fandai_yuming
	  nginx_install_status

	  install_ssltls
	  certs_status


	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/reverse-proxy-domain.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
	  sed -i "s|fandaicom|$fandai_yuming|g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"


	  nginx_http_on || return 1

	  kpanel_web_reload_site || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }

	  nginx_web_on

		;;


	  25)
	  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ]; then
		  echo "该模板会开放应用直连端口，暂不支持创建时设置访问密码。" >&2
		  return 1
	  fi
	  clear
	  webname="Bitwarden"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming

	  docker run -d \
		--name bitwarden \
		--restart=always \
		-p 3280:80 \
		-v /home/web/html/$yuming/bitwarden/data:/data \
		vaultwarden/server

	  duankou=3280
	  ldnmp_Proxy ${yuming} 127.0.0.1 $duankou


		;;

	  26)
	  if [ -n "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ]; then
		  echo "该模板会开放应用直连端口，暂不支持创建时设置访问密码。" >&2
		  return 1
	  fi
	  clear
	  webname="halo"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming

	  docker run -d --name halo --restart=always -p 8010:8090 -v /home/web/html/$yuming/.halo2:/root/.halo2 halohub/halo:2

	  duankou=8010
	  ldnmp_Proxy ${yuming} 127.0.0.1 $duankou

		;;

	  27)
	  clear
	  webname="AI绘画提示词生成器"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  nginx_install_status


	  install_ssltls
	  certs_status

	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/html.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming

	  wget ${gh_proxy}github.com/kejilion/Website_source_code/raw/refs/heads/main/ai_prompt_generator.zip
	  unzip $(ls -t *.zip | head -n 1)
	  rm -f $(ls -t *.zip | head -n 1)

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  kpanel_web_reload_site || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }

	  nginx_web_on

		;;

	  28)
	  ldnmp_Proxy_backend
		;;


	  29)
	  stream_panel
		;;

	  30)
	  clear
	  webname="静态站点"
	  send_stats "安装$webname"
	  echo "开始部署 $webname"
	  add_yuming
	  repeat_add_yuming
	  nginx_install_status


	  install_ssltls
	  certs_status

	  kpanel_web_prepare_config || return 1
	  wget -O "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}" ${gh_proxy}raw.githubusercontent.com/kejilion/nginx/main/html.conf
	  sed -i "s/yuming.com/$yuming/g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  nginx_http_on || return 1

	  cd /home/web/html
	  prepare_ldnmp_site_root "$yuming" || return 1
	  cd $yuming


	  clear
	  echo -e "[${gl_huang}1/2${gl_bai}] 上传静态源码"
	  echo "-------------"
	  echo "目前只允许上传zip格式的源码包，请将源码包放到/home/web/html/${yuming}目录下"
	  read -e -p "也可以输入下载链接，远程下载源码包，直接回车将跳过远程下载： " url_download

	  if [ -n "$url_download" ]; then
		  wget "$url_download"
	  fi

	  unzip $(ls -t *.zip | head -n 1)
	  rm -f $(ls -t *.zip | head -n 1)

	  clear
	  echo -e "[${gl_huang}2/2${gl_bai}] index.html所在路径"
	  echo "-------------"
	  # find "$(realpath .)" -name "index.html" -print
	  find "$(realpath .)" -name "index.html" -print | xargs -I {} dirname {}

	  read -e -p "请输入index.html的路径，类似（/home/web/html/$yuming/index/）： " index_lujing

	  sed -i "s#root /var/www/html/$yuming/#root $index_lujing#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"
	  sed -i "s#/home/web/#/var/www/#g" "${KJ_WEB_STAGED_CONFIG:-/home/web/conf.d/$yuming.conf}"

	  normalize_ldnmp_site_permissions "$yuming" || return 1
	  kpanel_web_reload_site || { [ -z "${KJ_WEB_ACCESS_PASSWORD_FILE:-}" ] || return 1; }

	  nginx_web_on

		;;







	31)
	  ldnmp_web_status
	  ;;


	32)
	  local backup_rc=0
	  ldnmp_backup_menu || backup_rc=$?
	  break_end "$backup_rc"
	  continue
	  ;;


	33)
	  clear
	  send_stats "定时远程备份"
	  read -e -p "输入远程服务器IP: " useip
	  read -e -p "输入远程服务器密码: " usepasswd

	  cd ~
	  wget -O ${useip}_beifen.sh ${gh_proxy}raw.githubusercontent.com/kejilion/sh/main/beifen.sh > /dev/null 2>&1
	  chmod +x ${useip}_beifen.sh

	  sed -i "s/0.0.0.0/$useip/g" ${useip}_beifen.sh
	  sed -i "s/123456/$usepasswd/g" ${useip}_beifen.sh

	  echo "------------------------"
	  echo "1. 每周备份                 2. 每天备份"
	  read -e -p "请输入你的选择: " dingshi

	  case $dingshi in
		  1)
			  check_crontab_installed
			  read -e -p "选择每周备份的星期几 (0-6，0代表星期日): " weekday
			  (crontab -l ; echo "0 0 * * $weekday ./${useip}_beifen.sh") | crontab - > /dev/null 2>&1
			  ;;
		  2)
			  check_crontab_installed
			  read -e -p "选择每天备份的时间（小时，0-23）: " hour
			  (crontab -l ; echo "0 $hour * * * ./${useip}_beifen.sh") | crontab - > /dev/null 2>&1
			  ;;
		  *)
			  break  # 跳出
			  ;;
	  esac

	  install sshpass

	  ;;

	k)
	  kpanel_backup_center_dispatch menu web
	  ;;
	34)
	  root_use
	  local restore_rc=0
	  ldnmp_restore_menu || restore_rc=$?
	  break_end "$restore_rc"
	  continue
	  ;;


	35)
		web_security
		;;

	36)
		web_optimization
		;;


	37)
	  root_use
	  while true; do
		  clear
		  send_stats "更新LDNMP环境"
		  echo "更新LDNMP环境"
		  echo "------------------------"
		  ldnmp_v
		  echo "发现新版本的组件"
		  echo "------------------------"
		  check_docker_image_update nginx
		  if [ -n "$update_status" ]; then
			echo -e "${gl_huang}nginx $update_status${gl_bai}"
		  fi
		  check_docker_image_update php
		  if [ -n "$update_status" ]; then
			echo -e "${gl_huang}php $update_status${gl_bai}"
		  fi
		  check_docker_image_update mysql
		  if [ -n "$update_status" ]; then
			echo -e "${gl_huang}mysql $update_status${gl_bai}"
		  fi
		  check_docker_image_update redis
		  if [ -n "$update_status" ]; then
			echo -e "${gl_huang}redis $update_status${gl_bai}"
		  fi
		  echo "------------------------"
		  echo
		  echo "1. 更新nginx               2. 更新mysql              3. 更新php              4. 更新redis"
		  echo "------------------------"
		  echo "5. 更新完整环境"
		  echo "------------------------"
		  echo "0. 返回上一级选单"
		  echo "------------------------"
		  read -e -p "请输入你的选择: " sub_choice
		  local update_rc=0
		  case $sub_choice in
			  1)
			  nginx_upgrade || update_rc=$?

				  ;;

			  2)
			  local ldnmp_pods="mysql"
			  read -e -p "请输入${ldnmp_pods}版本号 （如: 8.0 8.3 8.4 9.0）（回车获取最新版）: " version
			  local version=${version:-latest}

			  cd /home/web/
			  cp /home/web/docker-compose.yml /home/web/docker-compose1.yml
			  sed -i "s/image: mysql/image: mysql:${version}/" /home/web/docker-compose.yml
			  docker rm -f $ldnmp_pods
			  docker images --filter=reference="$ldnmp_pods*" -q | xargs docker rmi > /dev/null 2>&1
			  docker compose up -d --force-recreate $ldnmp_pods
			  docker restart $ldnmp_pods
			  cp /home/web/docker-compose1.yml /home/web/docker-compose.yml
			  send_stats "更新$ldnmp_pods"
			  echo "更新${ldnmp_pods}完成"

				  ;;
			  3)
			  local ldnmp_pods="php"
			  read -e -p "请输入${ldnmp_pods}版本号 （如: 7.4 8.0 8.1 8.2 8.3）（回车获取最新版）: " version
			  local version=${version:-8.3}
			  cd /home/web/
			  cp /home/web/docker-compose.yml /home/web/docker-compose1.yml
			  sed -i "s/kjlion\///g" /home/web/docker-compose.yml > /dev/null 2>&1
			  sed -i "s/image: php:fpm-alpine/image: php:${version}-fpm-alpine/" /home/web/docker-compose.yml
			  docker rm -f $ldnmp_pods
			  docker images --filter=reference="$ldnmp_pods*" -q | xargs docker rmi > /dev/null 2>&1
  			  docker images --filter=reference="kjlion/${ldnmp_pods}*" -q | xargs docker rmi > /dev/null 2>&1
			  docker compose up -d --force-recreate $ldnmp_pods
			  docker exec php chown -R www-data:www-data /var/www/html

			  run_command docker exec php sed -i "s/dl-cdn.alpinelinux.org/mirrors.aliyun.com/g" /etc/apk/repositories > /dev/null 2>&1

			  docker exec php apk update
			  curl -sL ${gh_proxy}github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions -o /usr/local/bin/install-php-extensions
			  docker exec php mkdir -p /usr/local/bin/
			  docker cp /usr/local/bin/install-php-extensions php:/usr/local/bin/
			  docker exec php chmod +x /usr/local/bin/install-php-extensions
			  docker exec php install-php-extensions mysqli pdo_mysql gd intl zip exif bcmath opcache redis imagick soap


			  docker exec php sh -c 'echo "upload_max_filesize=50M " > /usr/local/etc/php/conf.d/uploads.ini' > /dev/null 2>&1
			  docker exec php sh -c 'echo "post_max_size=50M " > /usr/local/etc/php/conf.d/post.ini' > /dev/null 2>&1
			  docker exec php sh -c 'echo "memory_limit=512M" > /usr/local/etc/php/conf.d/memory.ini' > /dev/null 2>&1
			  docker exec php sh -c 'echo "max_execution_time=1200" > /usr/local/etc/php/conf.d/max_execution_time.ini' > /dev/null 2>&1
			  docker exec php sh -c 'echo "max_input_time=600" > /usr/local/etc/php/conf.d/max_input_time.ini' > /dev/null 2>&1
			  docker exec php sh -c 'echo "max_input_vars=5000" > /usr/local/etc/php/conf.d/max_input_vars.ini' > /dev/null 2>&1

			  fix_phpfpm_con $ldnmp_pods

			  docker restart $ldnmp_pods > /dev/null 2>&1
			  cp /home/web/docker-compose1.yml /home/web/docker-compose.yml
			  send_stats "更新$ldnmp_pods"
			  echo "更新${ldnmp_pods}完成"

				  ;;
			  4)
			  local ldnmp_pods="redis"
			  cd /home/web/
			  docker rm -f $ldnmp_pods
			  docker images --filter=reference="$ldnmp_pods*" -q | xargs docker rmi > /dev/null 2>&1
			  docker compose up -d --force-recreate $ldnmp_pods
			  docker restart $ldnmp_pods > /dev/null 2>&1
			  send_stats "更新$ldnmp_pods"
			  echo "更新${ldnmp_pods}完成"

				  ;;
			  5)
				read -e -p "$(echo -e "${gl_huang}提示: ${gl_bai}长时间不更新环境的用户，请慎重更新LDNMP环境，会有数据库更新失败的风险。确定更新LDNMP环境吗？(Y/N): ")" choice
				case "$choice" in
				  [Yy])
					ldnmp_upgrade_all || update_rc=$?
					;;
				  *)
					;;
				esac
				  ;;
			  *)
				  break
				  ;;
		  esac
		  break_end "$update_rc"
	  done


	  ;;

	38)
		root_use
		send_stats "卸载LDNMP环境"
		read -e -p "$(echo -e "${gl_hong}强烈建议：${gl_bai}先备份全部网站数据，再卸载LDNMP环境。确定删除所有网站数据吗？(Y/N): ")" choice
		case "$choice" in
		  [Yy])
			if ! ldnmp_uninstall_action false; then
				echo "LDNMP环境卸载失败，清理未完成，请检查上方错误。" >&2
				echo "按任意键继续..."
				read -n 1 -s -r
				continue
			fi
			;;
		  [Nn])

			;;
		  *)
			echo "无效的选择，请输入 Y 或 N。"
			;;
		esac
		;;

	0)
		kejilion
	  ;;

	*)
		echo "无效的输入!"
	esac
	if [ "${KJ_WEB_NONINTERACTIVE:-0}" = "1" ]; then
		if [ ! -f "/home/web/conf.d/${KJ_WEB_DOMAIN}.conf" ]; then
			echo "KPANEL_PROGRESS 100 kejilion.sh 建站产物不完整"
			return 1
		fi
		if kpanel_web_recipe_requires_document_root "$sub_choice" &&
			[ ! -d "/home/web/html/${KJ_WEB_DOMAIN}" ]; then
			echo "KPANEL_PROGRESS 100 kejilion.sh 建站产物不完整"
			return 1
		fi
		if ! docker exec nginx nginx -t >/dev/null 2>&1; then
			echo "KPANEL_PROGRESS 100 Nginx 配置校验失败"
			return 1
		fi
		kpanel_web_confirm_created_access || return 1
		echo "KPANEL_PROGRESS 100 kejilion.sh 原生建站产物已完成"
		return 0
	fi
	break_end

  done

}
