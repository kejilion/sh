#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "${test_root}"' EXIT

extract_fn() {
	local script_path="$1" fn_name="$2"
	awk -v name="${fn_name}" '
		$0 ~ "^" name "\\(\\) \\{" { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${script_path}"
}

for script_path in "${project_root}/kejilion.sh" "${project_root}/cn/kejilion.sh"; do
	menu_body="$(extract_fn "${script_path}" kejilion_main_prompt)
$(extract_fn "${script_path}" kejilion_sh)"
	kpanel_menu_body="$(extract_fn "${script_path}" kpanel_menu)"
	[ -n "${kpanel_menu_body}" ]

	grep -F 'grep -qxF "kpanel" /home/docker/appno.txt 2>/dev/null' <<<"${menu_body}" >/dev/null
	grep -F '17.  ${gl_bai}KPanel Web管理面板 ${kpanel_menu_status}' <<<"${menu_body}" >/dev/null
	grep -F 'kejilion.sh 的现代化网页管理界面' <<<"${menu_body}" >/dev/null
	grep -F '17) kpanel_menu && continue ;;' <<<"${menu_body}" >/dev/null
	grep -F 'KPanel管理          k app kpanel' "${script_path}" >/dev/null

	# Verify runtime navigation: 17 enters KPanel and returns directly to main menu (not app market).
	harness="${test_root}/harness.sh"
	{
		extract_fn "${script_path}" local_app_config_trusted
		printf '\n'
		extract_fn "${script_path}" resolve_app_config
		printf '\n'
		printf '%s\n\n%s\n' "${kpanel_menu_body}" "${menu_body}"
	} >"${harness}"

	fake_home="${test_root}/home"
	rm -rf -- "${fake_home}"
	mkdir -p "${fake_home}/apps" "${fake_home}/work"
	cat >"${fake_home}/apps/kpanel.conf" <<'EOF'
local app_id="kpanel"
cd "${HOME}/work"
printf '%s\n' "ENTER_KPANEL:${app_id}" >>"${TRACE_LOG}"
return "${KPANEL_APP_STATUS:-0}"
EOF

	trace_log="${test_root}/trace.log"
	: >"${trace_log}"
	HOME="${fake_home}" TRACE_LOG="${trace_log}" KPANEL_APP_STATUS=0 bash -c '
		source "$1"
		sh_v="test"
		gl_kjlan="" gl_huang="" gl_bai="" gl_lv="" gl_hui="" gl_hong=""
		clear() { :; }
		refresh_apps_catalog() { printf "%s\n" "REFRESH" >>"${TRACE_LOG}"; return "${REFRESH_STATUS:-0}"; }
		linux_panel() { printf "%s\n" "LINUX_PANEL:$*" >>"${TRACE_LOG}"; }
		break_end() { printf "%s\n" "BREAK_END" >>"${TRACE_LOG}"; }
		kejilion_sh
	' _ "${harness}" <<<"$(printf '17\n0\n')" >/dev/null

	# Should refresh once, enter kpanel, skip break_end, never enter linux_panel, then exit on 0.
	grep -Fx 'REFRESH' "${trace_log}" >/dev/null
	test "$(grep -cFx 'REFRESH' "${trace_log}")" -eq 1
	grep -Fx 'ENTER_KPANEL:kpanel' "${trace_log}" >/dev/null
	! grep -F 'LINUX_PANEL' "${trace_log}" >/dev/null
	! grep -Fx 'BREAK_END' "${trace_log}" >/dev/null

	# Verify error path: failed catalog refresh pauses via break_end and still never enters linux_panel.
	: >"${trace_log}"
	HOME="${fake_home}" TRACE_LOG="${trace_log}" REFRESH_STATUS=1 bash -c '
		source "$1"
		sh_v="test"
		gl_kjlan="" gl_huang="" gl_bai="" gl_lv="" gl_hui="" gl_hong=""
		clear() { :; }
		refresh_apps_catalog() { printf "%s\n" "REFRESH_FAIL" >>"${TRACE_LOG}"; return 1; }
		linux_panel() { printf "%s\n" "LINUX_PANEL:$*" >>"${TRACE_LOG}"; }
		break_end() { printf "%s\n" "BREAK_END" >>"${TRACE_LOG}"; }
		kejilion_sh
	' _ "${harness}" <<<"$(printf '17\n0\n')" >/dev/null

	grep -Fx 'REFRESH_FAIL' "${trace_log}" >/dev/null
	grep -Fx 'BREAK_END' "${trace_log}" >/dev/null
	! grep -F 'LINUX_PANEL' "${trace_log}" >/dev/null

	# Verify kpanel_menu restores working directory back to $HOME even after cd inside kpanel.conf.
	end_pwd="$(
		HOME="${fake_home}" TRACE_LOG="${trace_log}" KPANEL_APP_STATUS=0 bash -c '
			source "$1"
			gl_kjlan="" gl_bai="" gl_hong=""
			clear() { :; }
			refresh_apps_catalog() { return 0; }
			kpanel_menu >/dev/null
			pwd
		' _ "${harness}"
	)"
	test "${end_pwd}" = "${fake_home}"
done

printf '%s\n' 'PASS: KPanel main-menu shortcut smoke tests'
