#!/bin/bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

cd /tmp

echo "========== 1. CHECK OPERATING SYSTEM =========="

source /etc/os-release

test "$ID" = "debian"
test "$VERSION_ID" = "11"

echo "$PRETTY_NAME"

echo
echo "========== 2. PREPARE DEBIAN SECURITY ARCHIVE =========="

APT_TMP="$(mktemp -d)"

trap 'rm -rf "$APT_TMP"' EXIT

chmod 755 "$APT_TMP"

mkdir -p "$APT_TMP/lists/partial"

cat > "$APT_TMP/archive.list" <<'EOF'
deb [check-valid-until=no signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] https://archive.debian.org/debian-security bullseye-security main
EOF

APT_OPTIONS=(
    -o "Dir::Etc::sourcelist=$APT_TMP/archive.list"
    -o "Dir::Etc::sourceparts=-"
    -o "Dir::State::lists=$APT_TMP/lists"
)

echo
echo "========== 3. UPDATE ARCHIVE PACKAGE INDEX =========="

apt-get "${APT_OPTIONS[@]}" update

echo
echo "========== 4. INSTALL MISSING DEPENDENCY =========="

apt-get "${APT_OPTIONS[@]}" install \
    -y --no-install-recommends libmodbus5

dpkg-query -W libmodbus5

echo
echo "========== 5. INSTALL ZABBIX AGENT =========="

apt-get install -y --no-install-recommends \
    zabbix-agent

systemctl stop zabbix-agent

echo
echo "========== 6. CONFIGURE ZABBIX AGENT =========="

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

sed -i -E \
    '/^[[:space:]#]*ServerActive=/d' "$CONF"

echo
echo "========== 7. START ZABBIX AGENT =========="

systemctl enable zabbix-agent
systemctl restart zabbix-agent

sleep 3

echo
echo "========== 8. VERIFY INSTALLED PACKAGES =========="

dpkg-query -W libmodbus5 zabbix-agent

zabbix_agentd -V

echo
echo "========== 9. VERIFY AGENT STATUS =========="

systemctl is-active zabbix-agent
systemctl is-enabled zabbix-agent

echo
echo "========== 10. VERIFY CONFIGURATION =========="

grep -E \
    '^(Server|ServerActive|Hostname|ListenIP|ListenPort)=' \
    "$CONF"

echo
echo "========== 11. VERIFY LISTENING PORT =========="

ss -lnt | grep ':10050'

echo
echo "========== 12. CHECK AGENT LOG =========="

tail -n 20 /var/log/zabbix/zabbix_agentd.log

echo
echo "========== 13. CHECK YANDEX MONITORING AGENT =========="

systemctl is-active unified_agent

echo
echo "========== SECOND AGENT INSTALLED =========="
