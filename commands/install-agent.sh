#!/bin/bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

cd /tmp

echo "========== CHECK OPERATING SYSTEM =========="

cat /etc/os-release

source /etc/os-release

test "$ID" = "debian"
test "$VERSION_ID" = "11"

echo
echo "========== CHECK DISK SPACE =========="

df -h /
free -h

FREE_KB="$(df -Pk / | awk 'NR==2 {print $4}')"

if [ "$FREE_KB" -lt 153600 ]; then
    echo "ERROR: Insufficient free disk space."
    exit 1
fi

echo
echo "========== INSTALL ZABBIX REPOSITORY =========="

wget -O /tmp/zabbix-release.deb \
    'https://repo.zabbix.com/zabbix/8.0/release/debian/pool/main/z/zabbix-release/zabbix-release_latest_8.0+debian11_all.deb'

dpkg -i /tmp/zabbix-release.deb

apt-get update

echo
echo "========== CHECK AVAILABLE VERSION =========="

apt-cache policy zabbix-agent

CANDIDATE="$(apt-cache policy zabbix-agent |
    awk '/Candidate:/ {print $2}')"

if [[ "$CANDIDATE" != 2:8.0.* ]]; then
    echo "ERROR: Zabbix 8.0 package unavailable."
    exit 1
fi

echo
echo "========== INSTALL ZABBIX AGENT =========="

apt-get install -y --no-install-recommends zabbix-agent

systemctl stop zabbix-agent

echo
echo "========== CONFIGURE ZABBIX AGENT =========="

CONF="/etc/zabbix/zabbix_agentd.conf"

cp -an "$CONF" "$CONF.original"

set_config() {
    local key="$1"
    local value="$2"

    sed -i -E \
        "/^[[:space:]#]*${key}=/d" "$CONF"

    printf '%s=%s\n' "$key" "$value" >> "$CONF"
}

set_config Server 10.128.0.31
set_config Hostname netology-monitoring
set_config ListenIP 10.128.0.28
set_config ListenPort 10050

# Passive checks only
sed -i -E \
    '/^[[:space:]#]*ServerActive=/d' "$CONF"

echo
echo "========== START ZABBIX AGENT =========="

systemctl enable --now zabbix-agent

sleep 3

echo
echo "========== VERIFY AGENT =========="

zabbix_agentd -V

systemctl is-active zabbix-agent

systemctl is-enabled zabbix-agent

echo
echo "========== VERIFY CONFIGURATION =========="

grep -E '^(Server|ServerActive|Hostname|ListenIP|ListenPort)=' "$CONF"

echo
echo "========== VERIFY LISTENING PORT =========="

ss -lntp | grep ':10050'

echo
echo "========== ZABBIX AGENT LOG =========="

tail -n 20 /var/log/zabbix/zabbix_agentd.log

echo
echo "========== CHECK EXISTING MONITORING AGENT =========="

systemctl is-active unified_agent

echo
echo "========== AGENT INSTALLATION COMPLETED =========="
