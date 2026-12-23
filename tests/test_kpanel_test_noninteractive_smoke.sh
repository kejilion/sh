#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_script="${project_root}/kejilion.sh"
script_path="$(mktemp)"
fake_bin="$(mktemp -d)"
cleanup() {
	rm -f "$script_path" "$fake_bin/curl"
	rmdir "$fake_bin" 2>/dev/null || true
}
trap cleanup EXIT
sed 's/\r$//' "$source_script" >"$script_path"

mod_path="${project_root}/lib/tests_oracle.sh"
bash -n "${script_path}"
bash -n "${mod_path}"
grep -F 'kpanel_run_test_noninteractive() {' "${mod_path}" >/dev/null
grep -F '[ "${KJ_TEST_NONINTERACTIVE:-}" = "1" ] || return 2' "${mod_path}" >/dev/null
grep -F 'KPANEL_TEST_ITEM	yabs	hardware' "${mod_path}" >/dev/null
grep -F 'KPANEL_TEST_ITEM	nodequality	comprehensive' "${mod_path}" >/dev/null
grep -F 'https://raw.githubusercontent.com/i-abc/GB5/main/gb5-test.sh' "${mod_path}" >/dev/null
if grep -F 'bash.icu/gb5' "${script_path}" "${mod_path}" >/dev/null; then
	echo "retired GB5 short URL is still exposed" >&2
	exit 1
fi
grep -F 'kpanel_run_test_noninteractive "$@"' "${script_path}" >/dev/null
grep -F 'kpanel_run_remote_bash() {' "${mod_path}" >/dev/null
if sed -n '/^kpanel_run_test_noninteractive()/,/^linux_test()/p' "${mod_path}" | grep -Eq '\|[[:space:]]*(ba)?sh'; then
	echo "KPanel diagnostics must download scripts before execution so PTY stdin stays interactive" >&2
	exit 1
fi

protocol_body="$(
	awk '
		/^kpanel_test_catalog\(\) \{/ { capture=1 }
		capture { print }
		/^kpanel_run_test_noninteractive\(\) \{/ { in_dispatch=1 }
		capture && in_dispatch && /^}$/ { exit }
	' "${mod_path}"
)"
eval "${protocol_body}"

catalog="$(KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive list)"
item_count="$(printf '%s\n' "$catalog" | grep -c '^KPANEL_TEST_ITEM')"
category_count="$(printf '%s\n' "$catalog" | grep -c '^KPANEL_TEST_CATEGORY')"
[ "$item_count" -eq 17 ]
[ "$category_count" -eq 4 ]
printf '%s\n' "$catalog" | grep -F $'KPANEL_TEST_ITEM\tyabs\thardware\tYABS 性能测试' >/dev/null

if KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run unknown >/dev/null 2>&1; then
	echo "unknown test selector was accepted" >&2
	exit 1
fi
if KJ_TEST_NONINTERACTIVE=0 kpanel_run_test_noninteractive list >/dev/null 2>&1; then
	echo "machine protocol ran without opt-in marker" >&2
	exit 1
fi

printf '%s\n' \
	'#!/bin/bash' \
	'while [ "$#" -gt 0 ]; do' \
	'	if [ "$1" = "-o" ]; then output="$2"; shift 2; else shift; fi' \
	'done' \
	'printf '"'"'%s\n'"'"' "printf '"'"'mock-score=123\\n'"'"'" >"$output"' \
	>"$fake_bin/curl"
chmod +x "$fake_bin/curl"
send_stats() { :; }
result="$(PATH="$fake_bin:$PATH" KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run chatgpt)"
printf '%s\n' "$result" | grep -F 'mock-score=123' >/dev/null
printf '%s\n' "$result" | grep -F 'KPANEL_TEST_RESULT succeeded chatgpt' >/dev/null

printf '%s\n' '#!/bin/bash' 'exit 22' >"$fake_bin/curl"
set +e
failure_output="$(PATH="$fake_bin:$PATH" KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run chatgpt 2>&1)"
failure_status=$?
set -e
[ "$failure_status" -eq 22 ]
printf '%s\n' "$failure_output" | grep -F 'KPANEL_TEST_RESULT failed chatgpt' >/dev/null

# Verify the two speedtest-go modes without consuming bandwidth.
gh_proxy='https://'
uname() { echo x86_64; }
curl() { printf 'invalid release' >"${!#}"; }
if result="$(KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run speedtest 2>&1)"; then
	echo "unverified speed tool was accepted" >&2
	exit 1
fi
[[ "$result" == *"测速工具校验失败"* && "$result" == *"KPANEL_TEST_RESULT failed speedtest"* ]]

sha256sum() { cat >/dev/null; }
tar() { [[ "$*" == "-xzf tool.tar.gz speedtest-go" ]]; }
timeout() {
	case "$*" in
		"150 ./speedtest-go --mask-isp --thread 2 --search China --filter-cc=CN --protocol tcp") echo "Test Server: China" ;;
		"150 ./speedtest-go --mask-isp --thread 2") echo "Test Server: Auto" ;;
		*) return 64 ;;
	esac
	printf 'Download: 20.00 Mbps\nUpload: 10.00 Mbps\n'
}
for selector in superspeed speedtest; do
	grep -F $'KPANEL_TEST_ITEM\t'"$selector"$'\tnetwork\tspeedtest-go ' <<< "$catalog" >/dev/null
	result="$(KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run "$selector" 2>&1)"
	[[ "$result" == *"KPANEL_TEST_RESULT succeeded $selector"* && "$result" == *"20.00"* && "$result" == *"10.00"* ]]
	case "$selector" in
		superspeed) [[ "$result" == *"Test Server: China"* ]] ;;
		speedtest) [[ "$result" == *"Test Server: Auto"* ]] ;;
	esac
done

timeout() { printf 'Download: 5.1 Mbps\nUpload: 0.00 Mbps\n'; }
if result="$(KJ_TEST_NONINTERACTIVE=1 kpanel_run_test_noninteractive run superspeed 2>&1)"; then
	echo "incomplete speed test was accepted" >&2
	exit 1
fi
[[ "$result" == *"未获得完整"* && "$result" == *"KPANEL_TEST_RESULT failed superspeed"* ]]

printf '%s\n' "kpanel_test_noninteractive_smoke=pass"
