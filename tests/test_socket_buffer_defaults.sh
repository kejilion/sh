#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# TCP tuning must leave the socket defaults used by Netlink alone.
for script in lib/kernel_bbr.sh {en,jp,kr,tw}/kejilion.sh network-optimize.sh; do
    config=$(sed -n '/cat > "\$CONF" << SYSCTL$/,/^SYSCTL$/p' "$script")
    for direction in r w; do
        grep -Fq "net.ipv4.tcp_${direction}mem =" <<< "$config"
        if grep -Eq "^[[:space:]]*net[.]core[.]${direction}mem_default[[:space:]]*=" <<< "$config"; then
            echo "FAIL: $script overrides global socket defaults" >&2
            exit 1
        fi
    done
done
echo "PASS: TCP tuning preserves global socket defaults"
