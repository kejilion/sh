#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script_path="${project_root}/kejilion.sh"
ldnmp_mod="${project_root}/lib/ldnmp.sh"

bash -n "${script_path}"
bash -n "${ldnmp_mod}"

for function_name in \
	ldnmp_environment_status \
	ldnmp_environment_catalog \
	ldnmp_environment_install \
	ldnmp_protection_action \
	ldnmp_optimization_mode \
	ldnmp_optimization_action \
	ldnmp_update_action \
	ldnmp_backup_action \
	ldnmp_backup_delete_action \
	ldnmp_restore_action \
	ldnmp_uninstall_action \
	ldnmp_environment_menu \
	kpanel_ldnmp_dispatch; do
	grep -F "${function_name}() {" "${ldnmp_mod}" >/dev/null
done

grep -F '[ "${KJ_LDNMP_NONINTERACTIVE:-}" = "1" ] ||' "${script_path}" >/dev/null
grep -F 'KPANEL_LDNMP_PROTOCOL 1' "${ldnmp_mod}" >/dev/null
grep -F 'KPANEL_LDNMP_EVENT {' "${ldnmp_mod}" >/dev/null
grep -F 'KPANEL_LDNMP_RESULT %s' "${ldnmp_mod}" >/dev/null
grep -F '/var/lib/kejilion-panel/environment-jobs/*.receipt|' "${ldnmp_mod}" >/dev/null
grep -F '/home/docker/kpanel/data/agent/environment-jobs/*.receipt)' "${ldnmp_mod}" >/dev/null
grep -F "grep -Eq '^web_[0-9]{14}\\.tar\\.gz$'" "${ldnmp_mod}" >/dev/null
grep -F 'docker compose -f "$stage/web/docker-compose.yml" config -q' "${ldnmp_mod}" >/dev/null
grep -F 'kpanel_ldnmp_dispatch "$@"' "${script_path}" >/dev/null
grep -F '/run/lock/kejilion-web-environment.lock' "${ldnmp_mod}" >/dev/null
grep -F 'kpanel_ldnmp_run backup.delete ldnmp_backup_delete_action "$@"' "${ldnmp_mod}" >/dev/null
grep -F 'ldnmp_optimization_mode standard' "${ldnmp_mod}" >/dev/null
grep -F 'ldnmp_optimization_mode high' "${ldnmp_mod}" >/dev/null
grep -F 'ldnmp_backup_action || return 1' "${ldnmp_mod}" >/dev/null
grep -F 'ldnmp_environment_menu' "${ldnmp_mod}" >/dev/null
grep -F '/var/lib/kejilion-panel/environment-jobs/*.secret)' "${ldnmp_mod}" >/dev/null
grep -F 'cloudflare-fail2ban|cloudflare-shield)' "${ldnmp_mod}" >/dev/null
grep -F 'rm -f -- "$KJ_LDNMP_SECRET_FILE"' "${ldnmp_mod}" >/dev/null

# The original k web menu remains present and keeps its established selectors.
for menu_line in \
	'1.   ${gl_bai}安装LDNMP环境' \
	'32.  ${gl_bai}备份全站数据' \
	'34.  ${gl_bai}还原全站数据' \
	'37.  ${gl_bai}更新LDNMP环境' \
	'38.  ${gl_bai}卸载LDNMP环境'; do
	grep -F "${menu_line}" "${ldnmp_mod}" >/dev/null
done

protocol_guard_body="$(
	awk '
		/^kpanel_protocol_active\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${script_path}"
)"
eval "${protocol_guard_body}"
KJ_LDNMP_NONINTERACTIVE=1
kpanel_protocol_active

printf '%s\n' "kpanel_ldnmp_environment_smoke=pass"

# Exercise the actual menu branch without touching Docker or /home/web.
uninstall_branch="$(sed -n '/^\t\t\tif ! ldnmp_uninstall_action false; then$/,/^\t\t\tfi$/p' "$ldnmp_mod")"
[ -n "$uninstall_branch" ]
output="$(
    ldnmp_uninstall_action() { return 42; }
    read() { :; }
    for attempt in 1; do
        eval "$uninstall_branch" 2>&1
        echo 'unexpected completion'
    done
    echo 'menu remains available'
)"
[[ "$output" == *'LDNMP环境卸载失败'* ]]
[[ "$output" == *'menu remains available'* ]]
[[ "$output" != *'unexpected completion'* ]]
printf '%s\n' "ldnmp_uninstall_failure_feedback=pass"
