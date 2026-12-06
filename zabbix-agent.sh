#!/bin/bash
# Adaptation of lecture slide 71 for Ubuntu 24.04 and Zabbix 8.0.
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
NAME="${1:?hostname}"; IP="${2:?agent IP}"; SERVER="${3:?server IP}"
[[ "$NAME" =~ ^subbotinsd-[12]$ ]]
test "$(id -u)" = 0
. /etc/os-release
[[ "$ID" = ubuntu && "$VERSION_ID" = 24.04 ]]
for f in bash-metric.sh python-metric.py fio.txt hw03-agent.conf; do
    test -s "/vagrant/scripts/$f"
done
apt-get update
apt-get install -y ca-certificates curl python3 iputils-ping
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
curl -fSL --retry 2 'https://repo.zabbix.com/zabbix/8.0/release/ubuntu/pool/main/z/zabbix-release/zabbix-release_latest_8.0+ubuntu24.04_all.deb' -o "$TMP/zabbix-release.deb"
dpkg -i "$TMP/zabbix-release.deb"
apt-get update
apt-get install -y zabbix-agent
install -d -m 0755 /opt/netology-hw03
for f in bash-metric.sh python-metric.py fio.txt; do
    install -m 0644 "/vagrant/scripts/$f" "/opt/netology-hw03/$f"
done
CONF=/etc/zabbix/zabbix_agentd.conf
EXTRA=/etc/zabbix/netology-hw03.conf
install -m 0644 /vagrant/scripts/hw03-agent.conf "$EXTRA"
python3 - "$CONF" "$NAME" "$IP" "$SERVER" "$EXTRA" <<'PY'
from pathlib import Path
import ipaddress
import sys
p = Path(sys.argv[1]); name, ip, server, extra = sys.argv[2:]
for addr in (ip, server):
    ipaddress.IPv4Address(addr)
values = {'Hostname': name, 'ListenIP': ip, 'ListenPort': '10050',
          'Server': server, 'ServerActive': '', 'StartAgents': '3'}
lines = [line for line in p.read_text().splitlines()
         if not any(line.startswith(k+'=') for k in values)
         and line != 'Include='+extra]
lines.extend(k+'='+v for k,v in values.items() if v)
lines.append('Include='+extra)
p.write_text('\n'.join(lines)+'\n')
PY
# Validate the parameters before enabling the service.
for key in 'agent.ping' 'agent.hostname' 'hw03.ram.used' 'hw03.bash[1]' 'hw03.bash[2]' 'hw03.python[1]' 'hw03.python[2]' 'hw03.python[-ping,127.0.0.1]' 'hw03.python[-simple_print,Hello-Netology]' 'hw03.python[qwerty,12345]'; do
    result=$(sudo -u zabbix /usr/sbin/zabbix_agentd -c "$CONF" -t "$key")
    printf '%s\n' "$result"
    [[ "$result" != *ZBX_NOTSUPPORTED* && "$result" != *'[m|'* ]]
done
systemctl enable zabbix-agent
systemctl restart zabbix-agent
systemctl is-active zabbix-agent
