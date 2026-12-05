#!/bin/bash

set -Eeuo pipefail

cd /tmp

echo "========== 1. CHECK INSTALLED PACKAGES =========="

dpkg-query -W \
    postgresql \
    apache2 \
    zabbix-server-pgsql \
    zabbix-agent \
    zabbix-frontend-php \
    zabbix-sql-scripts

echo
echo "========== 2. FIND DATABASE SCHEMA =========="

SQL_FILE="$(dpkg -L zabbix-sql-scripts |
    grep -E '/postgresql/server\.sql\.gz$')"

test -f "$SQL_FILE"

echo "SQL schema: $SQL_FILE"

echo
echo "========== 3. CHECK POSTGRESQL DATABASE =========="

systemctl is-active postgresql

TABLE_COUNT="$(runuser -u postgres -- psql \
    -d zabbix \
    -tAc "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public';")"

echo "Existing database tables: $TABLE_COUNT"

if [ "$TABLE_COUNT" != "0" ]; then
    echo "Database is not empty. Stop to protect existing data."
    exit 1
fi

echo
echo "========== 4. SET DATABASE PASSWORD =========="

DB_PASSWORD="$(openssl rand -hex 24)"

runuser -u postgres -- psql \
    -v ON_ERROR_STOP=1 <<SQL
ALTER ROLE zabbix WITH LOGIN PASSWORD '$DB_PASSWORD';
SQL

echo "Database password: SET"

echo
echo "========== 5. IMPORT DATABASE SCHEMA =========="

zcat "$SQL_FILE" |
    PGPASSWORD="$DB_PASSWORD" psql \
        -h 127.0.0.1 \
        -U zabbix \
        -d zabbix \
        -v ON_ERROR_STOP=1 \
        > /tmp/zabbix-schema-import.log

echo "Database schema: IMPORTED"

echo
echo "========== 6. CONFIGURE ZABBIX SERVER =========="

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

echo "Zabbix server configuration: COMPLETED"

echo
echo "========== 7. CONFIGURE FIRST AGENT =========="

AGENT_CONF="/etc/zabbix/zabbix_agentd.conf"

set_config "$AGENT_CONF" Server 127.0.0.1
set_config "$AGENT_CONF" ServerActive 127.0.0.1
set_config "$AGENT_CONF" ListenIP 127.0.0.1
set_config "$AGENT_CONF" Hostname "Zabbix server"

echo
echo "========== 8. START SERVICES =========="

systemctl enable \
    postgresql \
    zabbix-server \
    zabbix-agent \
    apache2

apache2ctl configtest

systemctl restart \
    zabbix-server \
    zabbix-agent \
    apache2

sleep 10

echo
echo "========== 9. VERIFY VERSIONS =========="

psql --version
php --version
apache2 -v
zabbix_server -V
zabbix_agentd -V

echo
echo "========== 10. VERIFY SERVICES =========="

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
echo "========== 11. VERIFY DATABASE =========="

runuser -u postgres -- psql \
    -d zabbix \
    -c "SELECT COUNT(*) AS database_tables FROM information_schema.tables WHERE table_schema='public';"

runuser -u postgres -- psql \
    -d zabbix \
    -c "SELECT mandatory, optional FROM dbversion;"

echo
echo "========== 12. VERIFY FIRST AGENT =========="

echo "Agent ping:"
zabbix_get -s 127.0.0.1 -k agent.ping

echo "Agent hostname:"
zabbix_get -s 127.0.0.1 -k agent.hostname

echo "System uptime:"
zabbix_get -s 127.0.0.1 -k system.uptime

echo
echo "========== 13. VERIFY WEB INTERFACE =========="

curl -fsSL \
    -o /dev/null \
    -w 'HTTP status: %{http_code}\n' \
    http://127.0.0.1/zabbix/

echo
echo "========== 14. VERIFY LISTENING PORTS =========="

ss -lntp | grep -E ':(80|5432|10050|10051)[[:space:]]'

echo
echo "========== 15. ZABBIX SERVER LOG =========="

tail -n 25 /var/log/zabbix/zabbix_server.log

echo
echo "========== 16. ZABBIX AGENT LOG =========="

tail -n 20 /var/log/zabbix/zabbix_agentd.log

echo
echo "========== SERVER INSTALLATION COMPLETED =========="
