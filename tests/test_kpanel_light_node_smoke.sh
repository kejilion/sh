#!/bin/bash
set -euo pipefail

project_root="${PROJECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
script_path="${SCRIPT_PATH:-${project_root}/kejilion.sh}"
temporary_dir="$(mktemp -d)"
trap 'rm -rf -- "${temporary_dir}"' EXIT

normalized_script="${temporary_dir}/kejilion.sh"
{
	sed 's/\r$//' "${project_root}/lib/kpanel_node.sh"
	printf '\n'
	sed 's/\r$//' "${script_path}"
} >"${normalized_script}"
bash -n "${script_path}"
bash -n "${project_root}/lib/kpanel_node.sh"

extract_heredoc() {
	local marker="$1" terminator="$2" output="$3"
	awk -v marker="$marker" -v terminator="$terminator" '
		$0 == marker { capture=1; next }
		capture && $0 == terminator { exit }
		capture { print }
	' "${normalized_script}" >"${output}"
}

updater="${temporary_dir}/update.sh"
extract_heredoc "\tcat >>\"\$updater_temporary\" <<'KPANEL_NODE_UPDATE'" "KPANEL_NODE_UPDATE" "${updater}"
test -s "${updater}"
bash -n "${updater}"

file_service="${temporary_dir}/kejilion-node-file.service"
extract_heredoc "\tcat >/etc/systemd/system/kejilion-node-file.service <<'KPANEL_NODE_FILE_SERVICE'" "KPANEL_NODE_FILE_SERVICE" "${file_service}"
test -s "${file_service}"

protocol_body="$(
	awk '
		/^kpanel_protocol_active\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${normalized_script}"
)"
dispatch_body="$(
	awk '
		/^kpanel_node_dispatch\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${normalized_script}"
)"
join_body="$(
	awk '
		/^kpanel_node_join\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${normalized_script}"
)"
enrollment_body="$(
	awk '
		/^kpanel_node_stage_paths\(\) \{/ { capture=1 }
		/^kpanel_node_activate\(\) \{/ { exit }
		capture { print }
	' "${normalized_script}"
)"
activate_body="$(
	awk '
		/^kpanel_node_activate\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${normalized_script}"
)"
account_body="$(
	awk '
		/^kpanel_node_ensure_account\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${normalized_script}"
)"
service_body="$(sed -n "/^\[Unit\]$/,/^KPANEL_NODE_SERVICE$/p" "${normalized_script}" | head -n -1)"
terminal_service_body="$(sed -n "/^Description=KPanel Lightweight Node Root PTY Broker$/,/^KPANEL_NODE_TERMINAL_SERVICE$/p" "${normalized_script}" | head -n -1)"
ssh_login_service_body="$(sed -n "/^Description=KPanel SSH Login Event Collector$/,/^KPANEL_NODE_SSH_LOGIN_SERVICE$/p" "${normalized_script}" | head -n -1)"
timer_body="$(sed -n "/^\[Timer\]$/,/^KPANEL_NODE_UPDATE_TIMER$/p" "${normalized_script}" | head -n -1)"
openrc_service="${temporary_dir}/kejilion-node.openrc"
extract_heredoc "\tcat >\"\${KPANEL_NODE_OPENRC_DIR}/kejilion-node\" <<'KPANEL_NODE_OPENRC_SERVICE'" "KPANEL_NODE_OPENRC_SERVICE" "${openrc_service}"
openrc_terminal_service="${temporary_dir}/kejilion-node-terminal.openrc"
extract_heredoc "\tcat >\"\${KPANEL_NODE_OPENRC_DIR}/kejilion-node-terminal\" <<'KPANEL_NODE_OPENRC_TERMINAL_SERVICE'" "KPANEL_NODE_OPENRC_TERMINAL_SERVICE" "${openrc_terminal_service}"
openrc_ssh_login_service="${temporary_dir}/kejilion-node-ssh-login.openrc"
extract_heredoc "\tcat >\"\$KPANEL_NODE_SSH_LOGIN_SERVICE\" <<'KPANEL_NODE_OPENRC_SSH_LOGIN_SERVICE'" "KPANEL_NODE_OPENRC_SSH_LOGIN_SERVICE" "${openrc_ssh_login_service}"
openrc_file_service="${temporary_dir}/kejilion-node-file.openrc"
extract_heredoc "\tcat >\"\${KPANEL_NODE_OPENRC_DIR}/kejilion-node-file\" <<'KPANEL_NODE_OPENRC_FILE_SERVICE'" "KPANEL_NODE_OPENRC_FILE_SERVICE" "${openrc_file_service}"
openrc_update="${temporary_dir}/kejilion-node-update.openrc"
extract_heredoc "\tcat >\"\$KPANEL_NODE_UPDATE_PERIODIC\" <<'KPANEL_NODE_OPENRC_UPDATE'" "KPANEL_NODE_OPENRC_UPDATE" "${openrc_update}"
for marker in SERVICE TERMINAL_SERVICE SSH_LOGIN_SERVICE FILE_SERVICE UPDATE; do
	definition="${temporary_dir}/procd-${marker}.sh"
	awk -v marker="KPANEL_NODE_PROCD_${marker}" '
		index($0, "<<\047" marker "\047") { capture=1; next }
		capture && $0 == marker { exit }
		capture { print }
	' "$normalized_script" >"$definition"
	test -s "$definition"
	bash -n "$definition"
	if [ "$marker" != UPDATE ]; then
		grep -Fx '#!/bin/sh /etc/rc.common' "$definition" >/dev/null
		grep -Fx 'USE_PROCD=1' "$definition" >/dev/null
		grep -F 'procd_open_instance main' "$definition" >/dev/null
		grep -F 'procd_set_param stdout 1' "$definition" >/dev/null
		grep -F 'procd_set_param stderr 1' "$definition" >/dev/null
	fi
done
grep -F 'procd_set_param user kejilion-node' "${temporary_dir}/procd-SERVICE.sh" >/dev/null
grep -F 'procd_set_param group kejilion-node' "${temporary_dir}/procd-SERVICE.sh" >/dev/null
for marker in SERVICE SSH_LOGIN_SERVICE FILE_SERVICE; do
	grep -F 'procd_set_param no_new_privs 1' "${temporary_dir}/procd-${marker}.sh" >/dev/null
done
if grep -F no_new_privs "${temporary_dir}/procd-TERMINAL_SERVICE.sh"; then
	echo 'privileged terminal broker must preserve its existing privilege contract' >&2; exit 1
fi
grep -F 'procd_set_param user root' "${temporary_dir}/procd-TERMINAL_SERVICE.sh" >/dev/null
grep -F 'procd_set_param group kejilion-node' "${temporary_dir}/procd-SSH_LOGIN_SERVICE.sh" >/dev/null
grep -F 'exec /usr/local/lib/kejilion-node/update.sh update' "${temporary_dir}/procd-UPDATE.sh" >/dev/null
adapter_body="$(
	awk '
		/^kpanel_node_service_name\(\) \{/ { capture=1 }
		/^kpanel_node_preflight\(\) \{/ { exit }
		capture { print }
	' "${normalized_script}"
)"

printf '%s\n' "${protocol_body}" | grep -F '[ "${KJ_LIGHT_NODE_PROTOCOL:-}" = "1" ]' >/dev/null
grep -F 'KJ_LIGHT_NODE_PROTOCOL=1' "${normalized_script}" >/dev/null
grep -F 'kpanel_node_dispatch "$@"' "${normalized_script}" >/dev/null
printf '%s\n' "${dispatch_body}" | grep -F 'join) kpanel_node_join "$@"' >/dev/null
printf '%s\n' "${dispatch_body}" | grep -F 'status) kpanel_node_status' >/dev/null
printf '%s\n' "${dispatch_body}" | grep -F 'update) kpanel_node_update' >/dev/null
printf '%s\n' "${dispatch_body}" | grep -F 'uninstall|remove) kpanel_node_uninstall' >/dev/null

printf '%s\n' "${join_body}" | grep -F 'kpl1.*)' >/dev/null
printf '%s\n' "${join_body}" | grep -F 'kpanel_node_ensure_account || return 1' >/dev/null
printf '%s\n' "${join_body}" | grep -F "LC_ALL=C tr -cd '[:alnum:]_. -'" >/dev/null
printf '%s\n' "${join_body}" | grep -F 'kpanel_node_finalize_enrollment "$fingerprint"' >/dev/null
printf '%s\n' "${join_body}" | grep -F 'enroll --token "$token" --name "$node_name" --config "$KPANEL_NODE_STAGE_CONFIG"' >/dev/null
printf '%s\n' "${join_body}" | grep -F 'KPANEL_NODE_QUIET=1 "$KPANEL_NODE_UPDATER" "$update_mode"' >/dev/null
printf '%s\n' "${join_body}" | grep -F '✓ KPanel 轻量节点接入成功' >/dev/null
printf '%s\n' "${join_body}" | grep -F '新节点授权未生效，原有连接保持不变' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'KPANEL_NODE_ENROLLMENT_FINGERPRINT' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'mv -f -- "$KPANEL_NODE_STAGE_CONFIG" "$KPANEL_NODE_CONFIG"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'stat -c '\''%u:%g:%a'\'' "$KPANEL_NODE_CONFIG_DIR"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'chown root:root "$pending"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F '"$KPANEL_NODE_ENROLLMENT_STAGE"/.batch-enrollment-attempt.tmp-*' >/dev/null
if printf '%s\n' "${join_body}" | grep -F 'kpanel_node_cleanup_failed_join' >/dev/null; then
	echo "failed enrollment still removes the installed lightweight node" >&2
	exit 1
fi
printf '%s\n' "${join_body}" | grep -Eq '授权已保存|授權已儲存|authorization (has been )?saved' >/dev/null
printf '%s\n' "${join_body}" | grep -F '"$KPANEL_NODE_INSTALL_BIN" -d -o root -g kejilion-node' >/dev/null
printf '%s\n' "${account_body}" | grep -F 'useradd --system --user-group --no-create-home' >/dev/null
printf '%s\n' "${account_body}" | grep -F 'systemd-sysusers "$sysusers_config"' >/dev/null
printf '%s\n' "${account_body}" | grep -F 'adduser --system --group --no-create-home' >/dev/null
printf '%s\n' "${account_body}" | grep -F 'adduser -S -D -H' >/dev/null
printf '%s\n' "${account_body}" | grep -F 'id -gn kejilion-node' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'chown root:kejilion-node "$KPANEL_NODE_STAGE_CONFIG"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'chmod 0640 "$KPANEL_NODE_STAGE_CONFIG"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'chown root:root "$KPANEL_NODE_STAGE_TERMINAL"' >/dev/null
printf '%s\n' "${enrollment_body}" | grep -F 'chmod 0600 "$KPANEL_NODE_STAGE_TERMINAL"' >/dev/null
grep -F '[ -d /run/systemd/system ]' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_INSTALL_BIN="$(type -P install 2>/dev/null || true)"' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_SYSTEMCTL="$(type -P systemctl 2>/dev/null || true)"' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_SSH_LOGIN_SERVICE="${KPANEL_NODE_SYSTEMD_DIR}/kejilion-node-ssh-login.service"' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_OPENRC_DIR="/etc/init.d"' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_UPDATE_PERIODIC="/etc/periodic/hourly/kejilion-node-update"' "${normalized_script}" >/dev/null
grep -F 'KPANEL_NODE_SSH_LOGIN_EVENT="${KPANEL_NODE_SSH_LOGIN_RUNTIME}/ssh-login.json"' "${normalized_script}" >/dev/null
grep -F '"$KPANEL_NODE_INSTALL_BIN" -d -o root -g root' "${normalized_script}" >/dev/null
if grep -F $'\tinstall -d -o root' "${normalized_script}" >/dev/null; then
	echo "lightweight node installer is shadowed by the package install helper" >&2
	exit 1
fi
if printf '%s\n' "${join_body}" | grep -Eq 'docker|podman'; then
	echo "lightweight node installer unexpectedly depends on a container runtime" >&2
	exit 1
fi
if printf '%s\n' "${activate_body}" | grep -Eq 'enable --now|is-active --quiet'; then
	echo "lightweight node activation uses wrapper-incompatible systemctl arguments" >&2
	exit 1
fi

grep -F 'base_url="https://${github_host}/kejilion/KPanel/releases/latest/download"' "${updater}" >/dev/null
grep -F 'mirror_prefix="https://gh.kejilion.pro/"' "${updater}" >/dev/null
grep -F '# KPANEL_NODE_RUNTIME_GENERATION=7' "${updater}" >/dev/null
grep -F -- "--proto '=https' --proto-redir '=https' --tlsv1.2" "${updater}" >/dev/null
grep -F 'SHA256SUMS' "${updater}" >/dev/null
grep -F 'sha256sum' "${updater}" >/dev/null
grep -F "grep -Eq '^[^[:space:]]+ light-v1$'" "${updater}" >/dev/null
grep -F 'ensure_file_service_unit' "${updater}" >/dev/null
grep -F 'updater_service_action enable "$file_service"' "${updater}" >/dev/null
grep -F 'update_init_system=openrc' "${updater}" >/dev/null
grep -F 'rc-service "$service" restart' "${updater}" >/dev/null
grep -F '[ "${KPANEL_NODE_QUIET:-0}" != "1" ] || quiet=true' "${updater}" >/dev/null
grep -F 'if [ "$quiet" != true ] && [ -t 2 ]; then' "${updater}" >/dev/null
checksum_line="$(grep -n '^expected=' "${updater}" | cut -d: -f1)"
up_to_date_line="$(grep -n 'already up to date' "${updater}" | cut -d: -f1)"
test -n "${checksum_line}" -a -n "${up_to_date_line}" -a "${checksum_line}" -lt "${up_to_date_line}"
grep -F 'service_running_current kejilion-node.service' "${updater}" >/dev/null
if grep -F 'light-terminal-v1' "${normalized_script}" >/dev/null; then
	echo "lightweight node installer still names the removed terminal protocol" >&2
	exit 1
fi
grep -F 'was rolled back' "${updater}" >/dev/null
printf '%s\n' "${join_body}" | grep -F 'kpb1.*) batch_token=true' >/dev/null
printf '%s\n' "${join_body}" | grep -F -- '--attempt-file "$KPANEL_NODE_STAGE_BATCH_ATTEMPT"' >/dev/null
if grep -Eq 'curl .*(-k|--insecure)' "${updater}"; then
	echo "lightweight node updater disables TLS verification" >&2
	exit 1
fi

printf '%s\n' "${service_body}" | grep -Fx 'User=kejilion-node' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'Wants=kejilion-node-terminal.service' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'NoNewPrivileges=true' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'ProtectSystem=strict' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'ProtectHome=true' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'CapabilityBoundingSet=' >/dev/null
printf '%s\n' "${service_body}" | grep -Fx 'RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'User=root' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'Group=root' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'ConditionPathExists=/etc/kejilion-node/terminal.json' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'ExecStart=/usr/local/lib/kejilion-node/kejilion-node terminal-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'ProtectSystem=false' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'ProtectHome=false' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'PrivateDevices=false' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'NoNewPrivileges=false' >/dev/null
printf '%s\n' "${terminal_service_body}" | grep -Fx 'UMask=0077' >/dev/null
if printf '%s\n' "${terminal_service_body}" | grep -Eq 'Listen(Stream|Datagram)=|ExecStart=.*(sshd|socket)'; then
	echo "lightweight terminal broker unexpectedly exposes a listener" >&2
	exit 1
fi
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'User=root' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'Group=kejilion-node' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'ExecStart=/usr/local/lib/kejilion-node/kejilion-node ssh-login-broker --output /run/kejilion-node-ssh/ssh-login.json' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'RuntimeDirectory=kejilion-node-ssh' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'RuntimeDirectoryMode=0750' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'ProtectSystem=strict' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'ProtectHome=true' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'RestrictAddressFamilies=AF_UNIX' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'CapabilityBoundingSet=CAP_DAC_READ_SEARCH' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'ReadWritePaths=/run/kejilion-node-ssh' >/dev/null
printf '%s\n' "${ssh_login_service_body}" | grep -Fx 'UMask=0027' >/dev/null
if printf '%s\n' "${ssh_login_service_body}" | grep -Eq 'Listen(Stream|Datagram)='; then
	echo "SSH login collector unexpectedly exposes a listener" >&2
	exit 1
fi
grep -Fx 'User=root' "${file_service}" >/dev/null
grep -Fx 'Group=root' "${file_service}" >/dev/null
grep -Fx 'ExecStart=/usr/local/lib/kejilion-node/kejilion-node file-broker --config /etc/kejilion-node/node.json --terminal-config /etc/kejilion-node/terminal.json' "${file_service}" >/dev/null
grep -Fx 'ConditionPathExists=/etc/kejilion-node/node.json' "${file_service}" >/dev/null
if grep -Fx 'ConditionPathExists=/etc/kejilion-node/terminal.json' "${file_service}" >/dev/null; then
	echo "lightweight node file broker still waits for terminal enrollment" >&2
	exit 1
fi
grep -Fx 'RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6' "${file_service}" >/dev/null
if grep -Eq '^(ProtectSystem|ProtectHome|CapabilityBoundingSet)=' "${file_service}"; then
	echo "lightweight node file broker is isolated from the filesystem it must manage" >&2
	exit 1
fi
printf '%s\n' "${timer_body}" | grep -Fx 'OnUnitInactiveSec=1h' >/dev/null
printf '%s\n' "${timer_body}" | grep -Fx 'RandomizedDelaySec=15min' >/dev/null
printf '%s\n' "${timer_body}" | grep -Fx 'Persistent=true' >/dev/null

for openrc_definition in "${openrc_service}" "${openrc_terminal_service}" "${openrc_ssh_login_service}" "${openrc_file_service}"; do
	test -s "${openrc_definition}"
	grep -Fx '#!/sbin/openrc-run' "${openrc_definition}" >/dev/null
	grep -Fx 'supervisor="supervise-daemon"' "${openrc_definition}" >/dev/null
	grep -Fx 'stopgroup=true' "${openrc_definition}" >/dev/null
	grep -Fx 'respawn_max=0' "${openrc_definition}" >/dev/null
	grep -E '^output_logger="logger -t kejilion-node' "${openrc_definition}" >/dev/null
	grep -E '^error_logger="logger -t kejilion-node' "${openrc_definition}" >/dev/null
	if grep -Eq '^(output_log|error_log)=' "${openrc_definition}"; then
		echo "OpenRC lightweight-node service uses an unbounded private log file" >&2
		exit 1
	fi
done
grep -Fx 'command_user="kejilion-node:kejilion-node"' "${openrc_service}" >/dev/null
grep -Fx 'command_user="root:root"' "${openrc_terminal_service}" >/dev/null
grep -Fx 'command_user="root:kejilion-node"' "${openrc_ssh_login_service}" >/dev/null
grep -Fx 'command_user="root:root"' "${openrc_file_service}" >/dev/null
grep -Fx 'no_new_privs=true' "${openrc_service}" >/dev/null
grep -Fx 'no_new_privs=true' "${openrc_ssh_login_service}" >/dev/null
grep -Fx 'no_new_privs=true' "${openrc_file_service}" >/dev/null
grep -Fx 'exec /usr/local/lib/kejilion-node/update.sh update' "${openrc_update}" >/dev/null
grep -F 'random_value % 901' "${openrc_update}" >/dev/null
bash -n "${openrc_update}"

# Exercise the systemd-sysusers fallback used by minimal systemd hosts that do
# not ship useradd. The fake PATH intentionally contains no useradd/adduser.
fallback_bin="${temporary_dir}/fallback-bin"
fallback_marker="${temporary_dir}/account-created"
mkdir -p "${fallback_bin}"
cat >"${fallback_bin}/id" <<'MOCK_ID'
#!/bin/bash
if [ -f "${KPANEL_TEST_ACCOUNT_MARKER}" ]; then
	if [ "${1:-}" = "-gn" ]; then
		printf '%s\n' kejilion-node
	fi
	exit 0
fi
exit 1
MOCK_ID
cat >"${fallback_bin}/systemd-sysusers" <<'MOCK_SYSUSERS'
#!/bin/bash
grep -F 'u kejilion-node - "KPanel Lightweight Monitoring Node" /nonexistent ' "$1" >/dev/null
touch "${KPANEL_TEST_ACCOUNT_MARKER}"
MOCK_SYSUSERS
cat >"${fallback_bin}/mktemp" <<'MOCK_MKTEMP'
#!/bin/bash
/usr/bin/mktemp "$@"
MOCK_MKTEMP
cat >"${fallback_bin}/rm" <<'MOCK_RM'
#!/bin/bash
/usr/bin/rm "$@"
MOCK_RM
cat >"${fallback_bin}/grep" <<'MOCK_GREP'
#!/bin/bash
/usr/bin/grep "$@"
MOCK_GREP
cat >"${fallback_bin}/touch" <<'MOCK_TOUCH'
#!/bin/bash
/usr/bin/touch "$@"
MOCK_TOUCH
chmod +x "${fallback_bin}"/*
(
	export PATH="${fallback_bin}"
	export KPANEL_TEST_ACCOUNT_MARKER="${fallback_marker}"
	eval "${account_body}"
	kpanel_node_ensure_account
)
test -f "${fallback_marker}"

# Exercise the native systemctl path one unit at a time. kejilion.sh defines a
# compatibility wrapper named systemctl, so node lifecycle calls must bypass it.
systemctl_bin="${temporary_dir}/systemctl"
systemctl_log="${temporary_dir}/systemctl.log"
cat >"${systemctl_bin}" <<'MOCK_SYSTEMCTL'
#!/bin/bash
printf '%s\n' "$*" >>"${KPANEL_TEST_SYSTEMCTL_LOG}"
MOCK_SYSTEMCTL
chmod +x "${systemctl_bin}"
(
	export KPANEL_TEST_SYSTEMCTL_LOG="${systemctl_log}"
	eval "${adapter_body}"
	KPANEL_NODE_INIT_SYSTEM=systemd
	KPANEL_NODE_SYSTEMCTL="${systemctl_bin}"
	KPANEL_NODE_FILE_SERVICE="kejilion-node-file.service"
	KPANEL_NODE_TERMINAL_CONFIG="${temporary_dir}/missing-terminal.json"
	eval "${activate_body}"
	kpanel_node_activate
)
cat >"${temporary_dir}/expected-systemctl.log" <<'EXPECTED_SYSTEMCTL'
daemon-reload
disable kejilion-node-terminal.service
stop kejilion-node-terminal.service
enable kejilion-node.service
enable kejilion-node-ssh-login.service
enable kejilion-node-update.timer
start kejilion-node-ssh-login.service
start kejilion-node.service
start kejilion-node-update.timer
enable kejilion-node-file.service
start kejilion-node-file.service
is-active kejilion-node-ssh-login.service
is-active kejilion-node.service
EXPECTED_SYSTEMCTL
cmp "${temporary_dir}/expected-systemctl.log" "${systemctl_log}"

capable_systemctl_log="${temporary_dir}/capable-systemctl.log"
capable_terminal_config="${temporary_dir}/terminal.json"
touch "${capable_terminal_config}"
(
	export KPANEL_TEST_SYSTEMCTL_LOG="${capable_systemctl_log}"
	eval "${adapter_body}"
	KPANEL_NODE_INIT_SYSTEM=systemd
	KPANEL_NODE_SYSTEMCTL="${systemctl_bin}"
	KPANEL_NODE_FILE_SERVICE="kejilion-node-file.service"
	KPANEL_NODE_TERMINAL_CONFIG="${capable_terminal_config}"
	eval "${activate_body}"
	kpanel_node_activate
)
cat >"${temporary_dir}/expected-capable-systemctl.log" <<'EXPECTED_CAPABLE_SYSTEMCTL'
daemon-reload
enable kejilion-node-terminal.service
enable kejilion-node.service
enable kejilion-node-ssh-login.service
enable kejilion-node-update.timer
start kejilion-node-terminal.service
start kejilion-node-ssh-login.service
start kejilion-node.service
start kejilion-node-update.timer
is-active kejilion-node-terminal.service
enable kejilion-node-file.service
start kejilion-node-file.service
is-active kejilion-node-ssh-login.service
is-active kejilion-node.service
EXPECTED_CAPABLE_SYSTEMCTL
cmp "${temporary_dir}/expected-capable-systemctl.log" "${capable_systemctl_log}"

openrc_bin="${temporary_dir}/openrc-bin"
openrc_log="${temporary_dir}/openrc.log"
mkdir -p "${openrc_bin}" "${temporary_dir}/periodic/hourly"
cat >"${openrc_bin}/rc-service" <<'MOCK_RC_SERVICE'
#!/bin/bash
printf 'rc-service %s\n' "$*" >>"${KPANEL_TEST_OPENRC_LOG}"
MOCK_RC_SERVICE
cat >"${openrc_bin}/rc-update" <<'MOCK_RC_UPDATE'
#!/bin/bash
printf 'rc-update %s\n' "$*" >>"${KPANEL_TEST_OPENRC_LOG}"
MOCK_RC_UPDATE
cat >"${temporary_dir}/periodic/hourly/kejilion-node-update" <<'MOCK_OPENRC_UPDATE'
#!/bin/sh
exit 0
MOCK_OPENRC_UPDATE
chmod +x "${openrc_bin}/rc-service" "${openrc_bin}/rc-update" "${temporary_dir}/periodic/hourly/kejilion-node-update"
(
	export KPANEL_TEST_OPENRC_LOG="${openrc_log}"
	eval "${adapter_body}"
	KPANEL_NODE_INIT_SYSTEM=openrc
	KPANEL_NODE_RC_SERVICE="${openrc_bin}/rc-service"
	KPANEL_NODE_RC_UPDATE="${openrc_bin}/rc-update"
	KPANEL_NODE_OPENRC_DIR="${temporary_dir}/init.d"
	KPANEL_NODE_UPDATE_PERIODIC="${temporary_dir}/periodic/hourly/kejilion-node-update"
	KPANEL_NODE_FILE_SERVICE="kejilion-node-file.service"
	KPANEL_NODE_TERMINAL_CONFIG="${temporary_dir}/missing-terminal.json"
	eval "${activate_body}"
	kpanel_node_activate
)
cat >"${temporary_dir}/expected-openrc.log" <<'EXPECTED_OPENRC'
rc-update del kejilion-node-terminal default
rc-service kejilion-node-terminal stop
rc-update add kejilion-node default
rc-update add kejilion-node-ssh-login default
rc-update add crond default
rc-service kejilion-node-ssh-login start
rc-service kejilion-node start
rc-service crond status
rc-update add kejilion-node-file default
rc-service kejilion-node-file start
rc-service kejilion-node-ssh-login status
rc-service kejilion-node status
EXPECTED_OPENRC
cmp "${temporary_dir}/expected-openrc.log" "${openrc_log}"

sanitized_name="$(printf '%s' 'edge_node-01 bad@name' | LC_ALL=C tr -cd '[:alnum:]_. -')"
test "${sanitized_name}" = 'edge_node-01 badname'

# Exercise the real join control flow across a post-enrollment service failure.
# The one-time token must not be consumed twice and the saved identity must
# survive so the same command can safely finish activation on the next run.
join_runtime="${temporary_dir}/join-runtime"
mkdir -p "${join_runtime}/bin"
cat >"${join_runtime}/install" <<'MOCK_INSTALL'
#!/bin/bash
mode=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		-m) mode="$2"; shift 2 ;;
		*) target="$1"; shift ;;
	esac
done
mkdir -p "$target"
[ -z "$mode" ] || chmod "$mode" "$target"
MOCK_INSTALL
cat >"${join_runtime}/systemctl" <<'MOCK_JOIN_SYSTEMCTL'
#!/bin/bash
printf '%s\n' "$*" >>"${KPANEL_TEST_JOIN_SYSTEMCTL_LOG}"
if [ "$*" = "start kejilion-node.service" ] && [ ! -f "${KPANEL_TEST_JOIN_FAIL_ONCE}" ]; then
	touch "${KPANEL_TEST_JOIN_FAIL_ONCE}"
	exit 1
fi
MOCK_JOIN_SYSTEMCTL
chmod +x "${join_runtime}/install" "${join_runtime}/systemctl"
(
	export KPANEL_TEST_JOIN_ROOT="${join_runtime}"
	export KPANEL_TEST_JOIN_SYSTEMCTL_LOG="${join_runtime}/systemctl.log"
	export KPANEL_TEST_JOIN_FAIL_ONCE="${join_runtime}/failed-once"
	eval "${adapter_body}"
	eval "${activate_body}"
	eval "${enrollment_body}"
	eval "${join_body}"
	eval "$(declare -f kpanel_node_prepare_stage_manifest | sed '1s/kpanel_node_prepare_stage_manifest/kpanel_node_prepare_stage_manifest_real/')"
	kpanel_node_prepare_stage_manifest() {
		if [ "${KPANEL_TEST_FAIL_MANIFEST_ONCE:-}" = 1 ] && [ ! -f "${KPANEL_TEST_JOIN_ROOT}/manifest-failed" ]; then
			touch "${KPANEL_TEST_JOIN_ROOT}/manifest-failed"
			return 1
		fi
		kpanel_node_prepare_stage_manifest_real "$@"
	}
	# Lock/concurrency execution is covered by test_kpanel_light_node_update.py;
	# this fixture tests enrollment retry and service activation only.
	kpanel_node_lock() { :; }
	kpanel_node_validate_config_dir() { :; }
	kpanel_node_paths() {
		KPANEL_NODE_HOME="${KPANEL_TEST_JOIN_ROOT}/home"
		KPANEL_NODE_BINARY="${KPANEL_NODE_HOME}/kejilion-node"
		KPANEL_NODE_UPDATER="${KPANEL_NODE_HOME}/update.sh"
		KPANEL_NODE_CONFIG_DIR="${KPANEL_TEST_JOIN_ROOT}/config"
		KPANEL_NODE_CONFIG="${KPANEL_NODE_CONFIG_DIR}/node.json"
		KPANEL_NODE_TERMINAL_CONFIG="${KPANEL_NODE_CONFIG_DIR}/terminal.json"
		KPANEL_NODE_ENROLLMENT_FINGERPRINT="${KPANEL_NODE_CONFIG_DIR}/enrollment-token.sha256"
		KPANEL_NODE_ENROLLMENT_STAGE="${KPANEL_NODE_CONFIG_DIR}/.enrollment-stage"
		KPANEL_NODE_FILE_SERVICE="kejilion-node-file.service"
		KPANEL_NODE_INIT_SYSTEM=systemd
		KPANEL_NODE_SYSTEMCTL="${KPANEL_TEST_JOIN_ROOT}/systemctl"
	}
	kpanel_node_preflight() {
		KPANEL_NODE_INSTALL_BIN="${KPANEL_TEST_JOIN_ROOT}/install"
	}
	# Package bootstrap has its own chroot-only fixture; never use the host's
	# package manager in this enrollment control-flow test.
	kpanel_node_ensure_dependencies() { :; }
	kpanel_node_ensure_account() { :; }
	kpanel_node_write_updater() {
		mkdir -p "${KPANEL_NODE_HOME}"
		cat >"${KPANEL_NODE_UPDATER}" <<'MOCK_UPDATER'
#!/bin/bash
if [ -f "${KPANEL_TEST_JOIN_ROOT}/fail-update" ]; then exit 1; fi
printf '%s|%s\n' "$1" "${KPANEL_NODE_QUIET:-0}" >>"${KPANEL_TEST_JOIN_ROOT}/updater-modes.log"
exit 0
MOCK_UPDATER
		cat >"${KPANEL_NODE_BINARY}" <<'MOCK_NODE'
#!/bin/bash
if [ "${1:-}" = "enroll" ]; then
	token="" name="" config="" attempt_file=""
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--token) token="$2"; shift 2 ;;
			--name) name="$2"; shift 2 ;;
			--config) config="$2"; shift 2 ;;
			--terminal-config) shift 2 ;;
			--attempt-file) attempt_file="$2"; shift 2 ;;
			*) shift ;;
		esac
	done
	printf '%s|%s|%s|%s\n' "$token" "$name" "$config" "$attempt_file" >>"${KPANEL_TEST_JOIN_ROOT}/enroll.log"
	[ "$token" != "kpl1.rejected-token" ] || exit 1
	if [ "$token" = "kpb1.response-lost" ] && [ ! -f "${KPANEL_TEST_JOIN_ROOT}/batch-response-lost" ]; then
		printf '%s\n' pending >"$attempt_file"
		chmod 0600 "$attempt_file"
		touch "${KPANEL_TEST_JOIN_ROOT}/batch-response-lost"
		exit 1
	fi
	printf '{"schemaVersion":1,"token":"%s"}\n' "$token" >"$config"
	[ -z "$attempt_file" ] || rm -f -- "$attempt_file"
	[ "$token" != "kpl1.partial-token" ] || exit 1
	printf '%s\n' 'KPanel lightweight node enrolled: a088f5e9fb50e6a698ae16f5c370a16b'
fi
if [ "${1:-}" = "version" ]; then printf '%s\n' '1.13.0 light-v1'; fi
MOCK_NODE
		chmod +x "${KPANEL_NODE_UPDATER}" "${KPANEL_NODE_BINARY}"
	}
	kpanel_node_write_units() { :; }
	# Git for Windows cannot represent the Linux UID boundary in this isolated
	# fixture. Linux/root ownership and hard-link checks run in the Python suite.
	kpanel_node_safe_regular_file() { [ -f "$1" ] && [ ! -L "$1" ]; }
	kpanel_node_clear_enrollment_stage() {
		kpanel_node_stage_paths
		[ ! -e "$KPANEL_NODE_ENROLLMENT_STAGE" ] || rm -rf -- "$KPANEL_NODE_ENROLLMENT_STAGE"
	}
	chown() { :; }
	kpanel_node_paths
	touch "${KPANEL_TEST_JOIN_ROOT}/fail-update"
	if kpanel_node_join 'kpl1.test-token'; then
		echo "join unexpectedly succeeded despite injected updater failure" >&2
		exit 1
	fi
	test -x "${KPANEL_NODE_UPDATER}"
	test ! -f "${KPANEL_NODE_CONFIG}"
	rm "${KPANEL_TEST_JOIN_ROOT}/fail-update"
	if kpanel_node_join 'kpl1.test-token'; then
		echo "first join unexpectedly succeeded despite injected activation failure" >&2
		exit 1
	fi
	test -f "${KPANEL_NODE_CONFIG}"
	kpanel_node_join 'kpl1.test-token'
	test "$(wc -l <"${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 1
	grep -F '"token":"kpl1.test-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	old_fingerprint="$(cat "${KPANEL_NODE_ENROLLMENT_FINGERPRINT}")"
	if kpanel_node_join 'kpl1.rejected-token' --name 'Rejected Node'; then
		echo "join unexpectedly accepted the rejected replacement token" >&2
		exit 1
	fi
	grep -F '"token":"kpl1.test-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(cat "${KPANEL_NODE_ENROLLMENT_FINGERPRINT}")" = "$old_fingerprint"
	replacement_output="$(kpanel_node_join 'kpl1.replacement-token' --name 'Replacement Node')"
	printf '%s\n' "$replacement_output" | grep -Fx '正在接入 KPanel 轻量节点，请稍候...' >/dev/null
	printf '%s\n' "$replacement_output" | grep -Fx '✓ KPanel 轻量节点接入成功' >/dev/null
	printf '%s\n' "$replacement_output" | grep -Fx '  节点 ID：a088f5e9fb50e6a698ae16f5c370a16b' >/dev/null
	printf '%s\n' "$replacement_output" | grep -Fx '  版本：1.13.0' >/dev/null
	printf '%s\n' "$replacement_output" | grep -Fx '  服务：运行中' >/dev/null
	printf '%s\n' "$replacement_output" | grep -Fx '  自动更新：已启用' >/dev/null
	if printf '%s\n' "$replacement_output" | grep -Eq 'Checking KPanel|Downloading KPanel|#{20,}|lightweight node enrolled:'; then
		echo "join output still contains updater or enrollment noise" >&2
		exit 1
	fi
	grep -F '"token":"kpl1.replacement-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	grep -F 'kpl1.replacement-token|Replacement Node|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log" >/dev/null
	test "$(wc -l <"${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 3
	if kpanel_node_join 'kpl1.partial-token' --name 'Partial Node'; then
		echo "join unexpectedly completed despite the injected post-enrollment write failure" >&2
		exit 1
	fi
	grep -F '"token":"kpl1.replacement-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	kpanel_node_join 'kpl1.partial-token' --name 'Partial Node'
	grep -F '"token":"kpl1.partial-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(grep -c '^kpl1.partial-token|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 1
	export KPANEL_TEST_FAIL_MANIFEST_ONCE=1
	if kpanel_node_join 'kpl1.recovery-token' --name 'Recovery Node'; then
		echo "join unexpectedly completed despite the injected post-enrollment interruption" >&2
		exit 1
	fi
	grep -F '"token":"kpl1.partial-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	kpanel_node_join 'kpl1.recovery-token' --name 'Recovery Node'
	grep -F '"token":"kpl1.recovery-token"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(grep -c '^kpl1.recovery-token|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 1
	kpanel_node_stage_paths
	batch_pre_attempt_token='kpb1.pre-attempt-interrupted'
	batch_pre_attempt_fingerprint="$(printf '%s' "$batch_pre_attempt_token" | sha256sum | awk '{print $1}')"
	mkdir -p "${KPANEL_NODE_ENROLLMENT_STAGE}"
	printf '%s\n' "$batch_pre_attempt_fingerprint" >"${KPANEL_NODE_STAGE_TOKEN}"
	chmod 0600 "${KPANEL_NODE_STAGE_TOKEN}"
	kpanel_node_join "$batch_pre_attempt_token" --name 'Batch Pre-attempt Node'
	grep -F '"token":"kpb1.pre-attempt-interrupted"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(grep -c '^kpb1.pre-attempt-interrupted|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 1
	if kpanel_node_join 'kpb1.response-lost' --name 'Batch Node'; then
		echo "batch join unexpectedly succeeded after the injected response loss" >&2
		exit 1
	fi
	test -f "${KPANEL_NODE_ENROLLMENT_STAGE}/batch-enrollment-attempt.json"
	kpanel_node_join 'kpb1.response-lost' --name 'Batch Node'
	grep -F '"token":"kpb1.response-lost"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(grep -c '^kpb1.response-lost|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 2
	grep -F 'kpb1.response-lost|Batch Node|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log" | grep -F '/batch-enrollment-attempt.json' >/dev/null
	test ! -e "${KPANEL_NODE_ENROLLMENT_STAGE}"
	rm -f "${KPANEL_TEST_JOIN_ROOT}/manifest-failed"
	if kpanel_node_join 'kpb1.manifest-interrupted' --name 'Batch Recovery Node'; then
		echo "batch join unexpectedly completed despite the injected post-enrollment interruption" >&2
		exit 1
	fi
	grep -F '"token":"kpb1.response-lost"' "${KPANEL_NODE_CONFIG}" >/dev/null
	kpanel_node_join 'kpb1.manifest-interrupted' --name 'Batch Recovery Node'
	grep -F '"token":"kpb1.manifest-interrupted"' "${KPANEL_NODE_CONFIG}" >/dev/null
	test "$(grep -c '^kpb1.manifest-interrupted|' "${KPANEL_TEST_JOIN_ROOT}/enroll.log")" -eq 1
	test ! -e "${KPANEL_NODE_ENROLLMENT_STAGE}"
	test "$(sed -n '1p' "${KPANEL_TEST_JOIN_ROOT}/updater-modes.log")" = 'install|1'
	test "$(sed -n '2p' "${KPANEL_TEST_JOIN_ROOT}/updater-modes.log")" = 'update|1'
)

echo "KPanel lightweight-node installer smoke checks passed."
