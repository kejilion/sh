#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script_path="${project_root}/kejilion.sh"
mod_path="${project_root}/lib/kpanel_tuning.sh"

bash -n "${script_path}"
bash -n "${mod_path}"
grep -F 'kpanel_set_dns_noninteractive() {' "${mod_path}" >/dev/null
grep -F 'kpanel_protocol_active() {' "${script_path}" >/dev/null
grep -F 'if ! kpanel_protocol_active; then' "${script_path}" >/dev/null
grep -F '[ "${KJ_DNS_NONINTERACTIVE:-}" = "1" ] || return 2' "${mod_path}" >/dev/null
grep -F 'KPANEL_DNS_MANAGER systemd-resolved' "${mod_path}" >/dev/null
grep -F 'KPANEL_DNS_MANAGER resolv.conf' "${mod_path}" >/dev/null
grep -F 'KPANEL_DNS_RESULT applied' "${mod_path}" >/dev/null
grep -F 'KPANEL_DNS_RESULT unchanged' "${mod_path}" >/dev/null
grep -F 'kpanel_dns_restore_file "$target" "$backup" "$existed" "$old_immutable"' "${mod_path}" >/dev/null
grep -F 'systemctl reload-or-restart systemd-resolved.service' "${mod_path}" >/dev/null
grep -F 'kpanel_set_dns_noninteractive "$@"' "${script_path}" >/dev/null

validator_body="$(
	awk '
		/^kpanel_dns_is_ipv4\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { completed++ }
		capture && completed == 2 { exit }
	' "${mod_path}"
)"
eval "${validator_body}"

kpanel_dns_is_ipv4 "1.1.1.1"
kpanel_dns_is_ipv4 "255.255.255.255"
if kpanel_dns_is_ipv4 "256.1.1.1" || kpanel_dns_is_ipv4 "1.1.1"; then
	echo "DNS IPv4 validator accepted an invalid address" >&2
	exit 1
fi
kpanel_dns_is_ipv6 "2606:4700:4700::1111"
if kpanel_dns_is_ipv6 "not-an-ip"; then
	echo "DNS IPv6 validator accepted an invalid address" >&2
	exit 1
fi

protocol_guard_body="$(
	awk '
		/^kpanel_protocol_active\(\) \{/ { capture=1 }
		capture { print }
		capture && /^}$/ { exit }
	' "${script_path}"
)"
eval "${protocol_guard_body}"
KJ_DNS_NONINTERACTIVE=1
kpanel_protocol_active
unset KJ_DNS_NONINTERACTIVE
if kpanel_protocol_active; then
	echo "KPanel protocol guard activated without a protocol environment variable" >&2
	exit 1
fi

printf '%s\n' "kpanel_dns_noninteractive_smoke=pass"
