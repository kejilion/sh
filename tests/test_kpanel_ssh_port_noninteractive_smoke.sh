#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script_paths=("${project_root}/kejilion.sh" "${project_root}/cn/kejilion.sh")
reference_adapter=""

for script_path in "${script_paths[@]}"; do
	bash -n "${script_path}"
	grep -F 'if ! kpanel_protocol_active; then' "${script_path}" >/dev/null
	grep -F 'kpanel_ssh_port_noninteractive() {' "${script_path}" >/dev/null
	grep -F '[ "${KJ_SSH_PORT_NONINTERACTIVE:-}" = "1" ] || return 2' "${script_path}" >/dev/null
	grep -F 'new_ssh_port "$new_port" || return 1' "${script_path}" >/dev/null
	grep -F 'ss -H -ltn' "${script_path}" >/dev/null
	grep -F '错误: SSH 新端口未进入监听状态' "${project_root}/lib/kpanel_tuning.sh" >/dev/null
	grep -F 'KPANEL_SSH_RESULT applied' "${script_path}" >/dev/null
	grep -F 'KPANEL_SSH_RESULT unchanged' "${script_path}" >/dev/null
	grep -F 'KPANEL_SSH_PORT $new_port' "${script_path}" >/dev/null
	grep -F 'kpanel_ssh_port_noninteractive "$@"' "${script_path}" >/dev/null

	# KPanel 入口只能包装现有主业务，不能复制或改写 new_ssh_port。
	test "$(grep -c '^new_ssh_port() {' "${script_path}")" -eq 1
	adapter_body="$({
		awk '
			/^kpanel_ssh_port_noninteractive\(\) \{/ { capture=1 }
			capture { print }
			capture && /^}$/ { exit }
		' "${script_path}"
	})"
	grep -F 'new_ssh_port "$new_port"' <<<"${adapter_body}" >/dev/null
	if grep -Eq 'sed -i|rm -rf /etc/ssh|systemctl (reload|restart)' <<<"${adapter_body}"; then
		echo "SSH adapter duplicated the existing SSH mutation logic in ${script_path}" >&2
		exit 1
	fi
	if [ -z "${reference_adapter}" ]; then
		reference_adapter="${adapter_body}"
	elif [ "${adapter_body}" != "${reference_adapter}" ]; then
		echo "SSH adapters are not synchronized: ${script_path}" >&2
		exit 1
	fi

	protocol_guard_body="$({
		awk '
			/^kpanel_protocol_active\(\) \{/ { capture=1 }
			capture { print }
			capture && /^}$/ { exit }
		' "${script_path}"
	})"
	eval "${protocol_guard_body}"
	KJ_SSH_PORT_NONINTERACTIVE=1
	kpanel_protocol_active
	unset KJ_SSH_PORT_NONINTERACTIVE
done

# 在临时目录模拟服务和防火墙，避免接触宿主机 SSH。
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
export sandbox PATH="$sandbox:$PATH"
cat >"$sandbox/systemctl" <<'EOF'
#!/bin/bash
case "$1" in
	is-active) [[ "$*" == 'is-active --quiet ssh.socket' && "$mode_test" == socket ]] ;;
	cat) [[ "$mode_test" == ssh ]] ;;
	*) echo "$*" >>"$sandbox/actions" ;;
esac
EOF
chmod +x "$sandbox/systemctl"
cd "$sandbox"
eval "$(
	{
		sed -n '/^ssh_port_listening() {/,/^}/p' "$script_path"
		sed -n '/^check_ssh_port_config() {/,/^new_ssh_port() {/p' "${project_root}/lib/kpanel_tuning.sh" | sed '$d'
		sed -n '/^new_ssh_port() {/,/^}/p' "${project_root}/lib/kpanel_tuning.sh"
	} | sed -e 's|/etc/ssh/sshd_config|./sshd_config|g' -e 's|/run/sshd|./run/sshd|g'
)"
sshd() { grep -q '^Port ' sshd_config; }
open_port() { echo "open $1" >> actions; }
sleep() { :; }
ss() {
	[[ "$*" == '-H -ltnp sport = :22222' ]] || return 1
	if [[ -n "$occupied" ]]; then
		echo 'users:(("other",pid=1,fd=3))'
	elif [[ "$ready" == yes ]] && grep -q '^restart ' actions; then
		echo 'users:(("sshd",pid=2,fd=3),("systemd",pid=1,fd=4))'
	fi
}

printf 'Port 22\nPasswordAuthentication no\n' >original
occupied=''
ready=yes
for mode_test in socket ssh sshd; do
	export mode_test
	cp original sshd_config
	: >actions
	new_ssh_port 22222
	grep -qx 'Port 22222' sshd_config
	grep -qx 'PasswordAuthentication no' sshd_config
	if [[ "$mode_test" == socket ]]; then
		expected=$'daemon-reload\nrestart ssh.socket ssh.service'
	else
		expected="restart $mode_test.service"
	fi
	[[ "$(cat actions)" == "open 22222"$'\n'"$expected" ]]
done

export mode_test=socket
ready=no
cp original sshd_config
: >actions
if new_ssh_port 22222; then exit 1; fi
cmp original sshd_config
[[ $(grep -c '^restart ssh.socket ssh.service$' actions) == 2 ]]
occupied=yes
: >actions
if new_ssh_port 22222; then exit 1; fi
cmp original sshd_config
[[ ! -s actions ]]

printf '%s\n' "kpanel_ssh_port_noninteractive_smoke=pass"
