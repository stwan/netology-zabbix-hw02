#!/bin/bash

set -Eeuo pipefail

export DEBIAN_FRONTEND=noninteractive

cd /tmp

echo "========== CHECK OPERATING SYSTEM =========="

cat /etc/os-release

source /etc/os-release

test "$ID" = "debian"
test "$VERSION_ID" = "12"

echo
echo "========== CHECK DISK AND MEMORY =========="

df -h /
free -h

echo
echo "========== INSTALL POSTGRESQL AND APACHE =========="

apt-get update

apt-get install -y \
    postgresql \
    apache2 \
    wget \
    curl \
    openssl \
    ca-certificates

systemctl enable --now postgresql

echo
echo "========== RESTRICT WEB ACCESS TO SSH TUNNEL =========="

sed -i -E \
    's/^Listen[[:space:]]+80$/Listen 127.0.0.1:80/' \
    /etc/apache2/ports.conf

apache2ctl configtest

systemctl restart apache2

echo
echo "========== INSTALL OFFICIAL ZABBIX REPOSITORY =========="

wget -O /tmp/zabbix-release.deb \
    'https://repo.zabbix.com/zabbix/8.0/release/debian/pool/main/z/zabbix-release/zabbix-release_latest_8.0+debian12_all.deb'

dpkg -i /tmp/zabbix-release.deb

apt-get update

echo
echo "========== CHECK AVAILABLE ZABBIX VERSION =========="

apt-cache policy zabbix-server-pgsql

echo
echo "========== INSTALL ZABBIX COMPONENTS =========="

apt-get install -y \
    zabbix-server-pgsql \
    zabbix-frontend-php \
    php8.2-pgsql \
    zabbix-apache-conf \
    zabbix-sql-scripts \
    zabbix-agent \
    zabbix-get

systemctl stop zabbix-server zabbix-agent

echo
echo "========== CHECK EXISTING DATABASE =========="

DB_EXISTS="$(runuser -u postgres -- psql \
    -tAc "SELECT 1 FROM pg_database WHERE datname='zabbix'")"

ROLE_EXISTS="$(runuser -u postgres -- psql \
    -tAc "SELECT 1 FROM pg_roles WHERE rolname='zabbix'")"

if [ "$DB_EXISTS" = "1" ] || [ "$ROLE_EXISTS" = "1" ]; then
    echo "ERROR: Zabbix database or role already exists."
    echo "Stop to avoid overwriting existing data."
    exit 1
fi

echo
echo "========== CREATE ZABBIX DATABASE =========="

DB_PASSWORD="$(openssl rand -hex 24)"

runuser -u postgres -- psql \
    -v ON_ERROR_STOP=1 <<SQL
CREATE ROLE zabbix LOGIN PASSWORD '$DB_PASSWORD';
CREATE DATABASE zabbix OWNER zabbix;
SQL

echo
echo "========== IMPORT INITIAL DATABASE SCHEMA =========="

test -f \
    /usr/share/zabbix-sql-scripts/postgresql/server.sql.gz

zcat /usr/share/zabbix-sql-scripts/postgresql/server.sql.gz |
    PGPASSWORD="$DB_PASSWORD" psql \
        -h 127.0.0.1 \
        -U zabbix \
        -d zabbix \
        -v ON_ERROR_STOP=1 \
        > /tmp/zabbix-schema-import.log

echo "Database schema: IMPORTED"

echo
echo "========== CONFIGURE ZABBIX SERVER =========="

set_config() {
    local file="$1"
    local key="$2"
    local value="$3"

    sed -i -E \
        "/^[[:space:]#]*${key}=/d" "$file"

    printf '%s=%s\n' "$key" "$value" >> "$file"
}

SERVER_CONF="/etc/zabbix/zabbix_server.conf"

set_config "$SERVER_CONF" DBHost 127.0.0.1
set_config "$SERVER_CONF" DBName zabbix
set_config "$SERVER_CONF" DBUser zabbix
set_config "$SERVER_CONF" DBPassword "$DB_PASSWORD"
set_config "$SERVER_CONF" ListenIP 127.0.0.1

chown root:zabbix "$SERVER_CONF"
chmod 640 "$SERVER_CONF"

unset DB_PASSWORD

echo
echo "========== CONFIGURE FIRST ZABBIX AGENT =========="

AGENT_CONF="/etc/zabbix/zabbix_agentd.conf"

set_config "$AGENT_CONF" Server 127.0.0.1
set_config "$AGENT_CONF" ServerActive 127.0.0.1
set_config "$AGENT_CONF" ListenIP 127.0.0.1
set_config "$AGENT_CONF" Hostname "Zabbix server"

echo
echo "========== START ZABBIX SERVICES =========="

systemctl enable \
    postgresql \
    zabbix-server \
    zabbix-agent \
    apache2

systemctl restart \
    zabbix-server \
    zabbix-agent \
    apache2

sleep 5

echo
echo "========== VERIFY SOFTWARE VERSIONS =========="

psql --version
php --version
apache2 -v
zabbix_server -V
zabbix_agentd -V

echo
echo "========== VERIFY SERVICES =========="

for service in \
    postgresql \
    zabbix-server \
    zabbix-agent \
    apache2
do
    printf '%s: ' "$service"
    systemctl is-active "$service"
done

echo
echo "========== VERIFY DATABASE =========="

runuser -u postgres -- psql \
    -d zabbix \
    -c "SELECT COUNT(*) AS database_tables FROM information_schema.tables WHERE table_schema='public';"

echo
echo "========== VERIFY FIRST AGENT =========="

zabbix_get -s 127.0.0.1 -k agent.ping

zabbix_get -s 127.0.0.1 -k agent.hostname

zabbix_get -s 127.0.0.1 -k system.uptime

echo
echo "========== VERIFY WEB INTERFACE =========="

curl -sS -L \
    -o /dev/null \
    -w 'HTTP status: %{http_code}\n' \
    http://127.0.0.1/zabbix/

echo
echo "========== VERIFY LISTENING PORTS =========="

ss -lntp | grep -E ':(80|5432|10050|10051)[[:space:]]'

echo
echo "========== ZABBIX SERVER LOG =========="

tail -n 20 /var/log/zabbix/zabbix_server.log

echo
echo "========== ZABBIX AGENT LOG =========="

tail -n 15 /var/log/zabbix/zabbix_agentd.log

echo
echo "========== INSTALLATION COMPLETED =========="
