# Домашнее задание к занятию «Система мониторинга Zabbix» — Subbotin Stanislav

## Задание 1

Установлен Zabbix Server с веб-интерфейсом на виртуальной машине `netology-zabbix` в Yandex Compute Cloud.

| Компонент | Версия |
|---|---|
| Операционная система | Debian 12 (bookworm) |
| PostgreSQL | 15.20 |
| Apache | 2.4.71 |
| PHP | 8.2.36 |
| Zabbix Server и Frontend | 8.0.0 |

Для сервера выбрана Debian 12 вместо Debian 11, указанной в задании, чтобы установить PostgreSQL 15 и PHP 8.2 из системных репозиториев и использовать Zabbix 8.0.0. Пакеты Zabbix установлены из официального репозитория. Созданы пользователь и база данных `zabbix`, импортирована начальная схема (230 таблиц). Службы PostgreSQL, Apache, Zabbix Server и Zabbix Agent имеют статус `active`. Проверка веб-интерфейса вернула HTTP 200. Доступ к веб-интерфейсу организован через SSH-туннель.

**Скриншот после успешной авторизации в административном интерфейсе Zabbix:**

![Административный интерфейс Zabbix](screenshots/01-zabbix-dashboard.png)

### Использованные команды

Установка выполнялась через Git Bash по SSH. Первоначальный скрипт остановился при проверке пути к SQL-файлу. В завершающем скрипте путь определён через `dpkg -L`: `/usr/share/zabbix/sql-scripts/postgresql/server.sql.gz`. Импорт и запуск служб завершены успешно. Ниже приведены фактически использованные скрипты; пароль базы данных генерируется на сервере и не публикуется.

<details>
<summary>install-server.sh</summary>

```bash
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
```

</details>

<details>
<summary>finish-server.sh</summary>

```bash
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
```

</details>


Для работы с веб-интерфейсом использован SSH-туннель (имя ключа и внешний адрес заменены обозначениями в примере):

```bash
ssh -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
    -i "$SSH_KEY" -L 127.0.0.1:8080:127.0.0.1:80 yc-user@SERVER_IP
```

В браузере выполнены первоначальная настройка и авторизация по адресу `http://127.0.0.1:8080/zabbix/`.

## Задание 2

Zabbix Agent 8.0.0 установлен на двух виртуальных машинах. Первый агент размещён на сервере Zabbix, второй — на ранее созданной ВМ `netology-monitoring` с Debian 11.

| Параметр | Zabbix server | netology-monitoring |
|---|---|---|
| ОС | Debian 12 | Debian 11 |
| Версия агента | 8.0.0 | 8.0.0 |
| Интерфейс агента | 127.0.0.1:10050 | 10.128.0.28:10050 |
| Разрешённый сервер (`Server`) | 127.0.0.1 | 10.128.0.31 |
| Шаблон | Linux by Zabbix agent | Linux by Zabbix agent |
| Проверка `agent.ping` | 1 | 1 |
| Доступность | Available | Available |

Второй агент настроен для пассивных проверок. При установке зависимость `libmodbus5` была недоступна в обычном репозитории безопасности Debian 11 (HTTP 404); пакет установлен из официального архива Debian с проверкой цифровых подписей. Постоянная конфигурация системных репозиториев для этого не изменялась. Существующий агент сбора метрик Yandex продолжил работу.

Второй хост добавлен через Zabbix API (`host.create`), к нему подключён шаблон `Linux by Zabbix agent`. Доступность обоих интерфейсов подтверждена через `host.get`, поступление значений — через `item.get` и веб-интерфейс.

**1. Раздел Data collection → Hosts (соответствует Configuration → Hosts в задании):**

![Два доступных хоста](screenshots/02-zabbix-hosts.png)

Оба хоста включены, индикаторы ZBX зелёные.

**2. Журнал Zabbix Agent:**

![Журнал агента](screenshots/03-zabbix-agent-log.png)

После первоначального запуска служб соединение первого агента с сервером восстановлено; это подтверждает запись `Active check configuration update from [127.0.0.1:10051] is working again`.

**3. Раздел Monitoring → Latest data для обоих хостов:**

![Последние данные двух хостов](screenshots/04-latest-data.png)

На момент создания скриншота загрузка CPU составила 0,6679% для `Zabbix server` и 0,05003% для `netology-monitoring`. Для обеих метрик отображается время последнего опроса.

### Использованные команды

Первый агент установлен и настроен в рамках задания 1. Ниже приведены фактически использованные скрипты установки второго агента, устранения ошибки зависимости и регистрации хоста через API. Пароли и токены в файлах не сохраняются.

<details>
<summary>install-agent.sh</summary>

```bash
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
```

</details>

<details>
<summary>finish-agent.sh</summary>

```bash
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
```

</details>

<details>
<summary>configure-hosts.py</summary>

```python
import json
import os
import time
import urllib.request
from datetime import datetime

URL = "http://127.0.0.1:8080/zabbix/api_jsonrpc.php"

TOKEN = None

opener = urllib.request.build_opener(
    urllib.request.ProxyHandler({})
)


def api(method, params):
    headers = {
        "Content-Type": "application/json-rpc"
    }

    if TOKEN:
        headers["Authorization"] = f"Bearer {TOKEN}"

    payload = {
        "jsonrpc": "2.0",
        "method": method,
        "params": params,
        "id": 1
    }

    request = urllib.request.Request(
        URL,
        data=json.dumps(payload).encode("utf-8"),
        headers=headers,
        method="POST"
    )

    with opener.open(request, timeout=30) as response:
        result = json.load(response)

    if "error" in result:
        raise RuntimeError(
            f"{method}: {result['error']}"
        )

    return result["result"]


def show(data):
    print(json.dumps(
        data,
        indent=2,
        ensure_ascii=False
    ))


print("========== 1. CHECK ZABBIX API ==========")

version = api("apiinfo.version", {})

print("Zabbix API version:", version)


print("\n========== 2. AUTHORIZATION ==========")

password = os.environ.pop("ZABBIX_PASSWORD")

TOKEN = api("user.login", {
    "username": "Admin",
    "password": password
})

del password

print("Authorization: OK")

try:

    print("\n========== 3. FIND HOST GROUP ==========")

    groups = api("hostgroup.get", {
        "output": ["groupid", "name"],
        "filter": {
            "name": ["Linux servers"]
        }
    })

    if len(groups) != 1:
        raise RuntimeError(
            "Linux servers group not found"
        )

    group_id = groups[0]["groupid"]

    show(groups)


    print("\n========== 4. FIND LINUX TEMPLATE ==========")

    templates = api("template.get", {
        "output": ["templateid", "host", "name"],
        "filter": {
            "host": ["Linux by Zabbix agent"]
        }
    })

    if len(templates) != 1:
        raise RuntimeError(
            "Linux passive agent template not found"
        )

    template_id = templates[0]["templateid"]

    show(templates)


    print("\n========== 5. CHECK EXISTING HOSTS ==========")

    first = api("host.get", {
        "output": ["hostid", "host", "status"],
        "filter": {
            "host": ["Zabbix server"]
        }
    })

    if len(first) != 1:
        raise RuntimeError(
            "First host not found"
        )

    show(first)

    second = api("host.get", {
        "output": ["hostid", "host", "status"],
        "filter": {
            "host": ["netology-monitoring"]
        },
        "selectInterfaces": "extend",
        "selectParentTemplates": [
            "templateid", "name"
        ]
    })


    print("\n========== 6. CREATE SECOND HOST ==========")

    if not second:

        result = api("host.create", {
            "host": "netology-monitoring",
            "name": "netology-monitoring",
            "status": 0,
            "interfaces": [{
                "type": 1,
                "main": 1,
                "useip": 1,
                "ip": "10.128.0.28",
                "dns": "",
                "port": "10050"
            }],
            "groups": [{
                "groupid": group_id
            }],
            "templates": [{
                "templateid": template_id
            }]
        })

        show(result)

        print("Second host: CREATED")

    else:

        print("Second host already exists.")
        print("Existing settings will not be overwritten.")
        show(second)


    print("\n========== 7. VERIFY BOTH HOSTS ==========")

    hosts = api("host.get", {
        "output": [
            "hostid",
            "host",
            "name",
            "status"
        ],
        "filter": {
            "host": [
                "Zabbix server",
                "netology-monitoring"
            ]
        },
        "selectInterfaces": [
            "ip",
            "port",
            "available",
            "error"
        ],
        "selectParentTemplates": [
            "templateid",
            "name"
        ]
    })

    show(hosts)

    if len(hosts) != 2:
        raise RuntimeError(
            "Expected two monitored hosts"
        )


    print("\n========== 8. CHECK RECEIVED METRICS ==========")

    keys = [
        "agent.ping",
        "agent.hostname",
        "agent.version",
        "system.uptime",
        "system.cpu.util",
        "vm.memory.size[available]"
    ]

    deadline = time.monotonic() + 120

    while True:

        all_ready = True

        for host in hosts:

            items = api("item.get", {
                "hostids": [host["hostid"]],
                "output": [
                    "name",
                    "key_",
                    "lastvalue",
                    "lastclock",
                    "state"
                ],
                "filter": {
                    "key_": keys,
                    "status": 0,
                    "type": [0, 7]
                }
            })

            received = [
                item for item in items
                if int(item.get("lastclock", 0)) > 0
                and int(item.get("state", 1)) == 0
            ]

            print(
                host["host"],
                "- metrics received:",
                len(received)
            )

            if not received:
                all_ready = False

            for item in received:

                stamp = datetime.fromtimestamp(
                    int(item["lastclock"])
                ).strftime("%Y-%m-%d %H:%M:%S")

                print(
                    f"  {item['key_']}: "
                    f"{item['lastvalue']} "
                    f"[{stamp}]"
                )

        if all_ready:
            print("\nBOTH HOSTS RECEIVING METRICS")
            break

        if time.monotonic() >= deadline:
            print("\nWaiting for some metrics.")
            print("Check Latest data in the browser.")
            break

        print("\nWaiting for next polling cycle...")
        time.sleep(15)


    print("\n========== 9. FINAL HOST STATUS ==========")

    show(api("host.get", {
        "output": [
            "hostid", "host", "status"
        ],
        "filter": {
            "host": [
                "Zabbix server",
                "netology-monitoring"
            ]
        },
        "selectInterfaces": [
            "ip", "port", "available", "error"
        ]
    }))

finally:

    api("user.logout", [])

    print("\nAPI session: CLOSED")

print("\n========== API CONFIGURATION COMPLETED ==========")
```

</details>


Проверка доступности обоих агентов непосредственно с сервера Zabbix:

```bash
for IP in 127.0.0.1 10.128.0.28; do
    zabbix_get -s "$IP" -k agent.ping
    zabbix_get -s "$IP" -k agent.hostname
    zabbix_get -s "$IP" -k agent.version
    zabbix_get -s "$IP" -k system.uptime
    zabbix_get -s "$IP" -k 'vm.memory.size[available]'
done
```

Проверка журнала первого агента на сервере:

```bash
sudo tail -n 25 /var/log/zabbix/zabbix_agentd.log
```

## Задание 3 со звёздочкой

На компьютере Windows установлен Zabbix Agent 8.0.0 (Win64). Хост и элемент данных созданы через Zabbix API. Агент работает в активном режиме через SSH-туннель.

| Параметр | Значение |
|---|---|
| Хост | netology-windows |
| Группа | Windows servers |
| ServerActive | 127.0.0.1:18051 |
| StartAgents | 0 |
| Состояние службы при проверке | Running |
| Метрика | C: Free disk space |
| Ключ | `vfs.fs.size[C:,free]` |
| Интервал сбора | 30 секунд |
| Единица измерения | B |

Для передачи данных локальный TCP-порт 18051 перенаправлен на порт 10051 сервера через SSH. Пассивные проверки отключены.

### Результат выполнения

В разделе Monitoring → Latest data получено значение свободного места на диске C: — 227,76 GB (обозначение интерфейса Zabbix), последний опрос — 8 секунд назад.

![Свободное место на диске C:](screenshots/05-windows-latest-data.png)

### Использованные команды

SSH-туннели для веб-интерфейса и активного агента:

```bash
ssh -f -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -i "$SSH_KEY" -L 127.0.0.1:8080:127.0.0.1:80 -L 127.0.0.1:18051:127.0.0.1:10051 "yc-user@$SERVER_IP"
```

<details>
<summary>configure-windows-host.py</summary>

```python
import json
import os
import urllib.request

URL = "http://127.0.0.1:8080/zabbix/api_jsonrpc.php"
HOST = "netology-windows"
KEY = "vfs.fs.size[C:,free]"

TOKEN = None

opener = urllib.request.build_opener(
    urllib.request.ProxyHandler({})
)


def api(method, params):
    headers = {
        "Content-Type": "application/json-rpc"
    }

    if TOKEN:
        headers["Authorization"] = f"Bearer {TOKEN}"

    payload = {
        "jsonrpc": "2.0",
        "method": method,
        "params": params,
        "id": 1
    }

    request = urllib.request.Request(
        URL,
        data=json.dumps(payload).encode("utf-8"),
        headers=headers,
        method="POST"
    )

    with opener.open(request, timeout=30) as response:
        result = json.load(response)

    if "error" in result:
        raise RuntimeError(
            f"{method}: {result['error']}"
        )

    return result["result"]


print("Zabbix API:", api("apiinfo.version", {}))

TOKEN = api("user.login", {
    "username": "Admin",
    "password": os.environ.pop("ZABBIX_PASSWORD")
})

print("Authorization: OK")

try:
    groups = api("hostgroup.get", {
        "output": ["groupid", "name"],
        "filter": {
            "name": ["Windows servers"]
        }
    })

    if groups:
        groupid = groups[0]["groupid"]
    else:
        result = api("hostgroup.create", {
            "name": "Windows servers"
        })
        groupid = result["groupids"][0]

    print("Windows group ID:", groupid)

    hosts = api("host.get", {
        "output": ["hostid", "host", "status"],
        "filter": {
            "host": [HOST]
        }
    })

    if hosts:
        hostid = hosts[0]["hostid"]

        if hosts[0]["status"] != "0":
            raise RuntimeError("Existing host is disabled")

        print("Windows host already exists")
    else:
        result = api("host.create", {
            "host": HOST,
            "name": HOST,
            "status": 0,
            "groups": [{
                "groupid": groupid
            }]
        })

        hostid = result["hostids"][0]

        print("Windows host: CREATED")

    print("Host ID:", hostid)

    items = api("item.get", {
        "hostids": [hostid],
        "output": [
            "itemid", "name", "key_",
            "type", "status", "value_type"
        ],
        "filter": {
            "key_": [KEY]
        }
    })

    if items:
        itemid = items[0]["itemid"]

        if (items[0]["type"] != "7"
                or items[0]["status"] != "0"
                or items[0]["value_type"] != "3"):
            raise RuntimeError(
                "Existing item configuration differs"
            )

        print("Disk metric already exists")
    else:
        result = api("item.create", {
            "name": "C: Free disk space",
            "key_": KEY,
            "hostid": hostid,
            "type": 7,
            "value_type": 3,
            "units": "B",
            "delay": "30s",
            "status": 0
        })

        itemid = result["itemids"][0]

        print("Disk metric: CREATED")

    print("Item ID:", itemid)

    print(json.dumps(
        api("item.get", {
            "itemids": [itemid],
            "output": [
                "name", "key_", "type",
                "units", "delay", "status"
            ]
        }),
        indent=2
    ))

finally:
    api("user.logout", [])
    print("API session: CLOSED")

print("WINDOWS HOST CONFIGURATION COMPLETED")
```

</details>

<details>
<summary>install-windows-agent.ps1</summary>

```powershell
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)

if (-not $principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    throw "Run Git Bash as Administrator"
}

if (-not [Environment]::Is64BitOperatingSystem) {
    throw "64-bit Windows is required"
}

$existing = Get-Service -Name 'Zabbix Agent' -ErrorAction SilentlyContinue

if ($existing) {
    throw "Zabbix Agent already installed. Existing settings preserved."
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$url = 'https://cdn.zabbix.com/zabbix/binaries/stable/8.0/8.0.0/zabbix_agent-8.0.0-windows-amd64-openssl.msi'

$msi = Join-Path $env:TEMP 'zabbix_agent-8.0.0-windows-amd64-openssl.msi'

Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing

Get-Item $msi | Select-Object Name, Length

$log = Join-Path $env:TEMP 'zabbix-agent-install.log'

$arguments = "/i `"$msi`" /qn /norestart /l*v `"$log`" HOSTNAME=netology-windows SERVER=127.0.0.1 SERVERACTIVE=127.0.0.1:18051 STARTAGENTS=0 STARTUPTYPE=manual SKIP=fw"

$process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -Wait -PassThru

Write-Host "MSI exit code: $($process.ExitCode)"

if ($process.ExitCode -notin @(0, 3010)) {
    throw "MSI installation failed. Log: $log"
}

Start-Service -Name 'Zabbix Agent'

Get-Service -Name 'Zabbix Agent' |
    Format-Table Name, Status, StartType

$directory = Join-Path $env:ProgramFiles 'Zabbix Agent'
$conf = Join-Path $directory 'zabbix_agentd.conf'
$exe = Join-Path $directory 'zabbix_agentd.exe'

Select-String -Path $conf -Pattern '^(Hostname|Server|ServerActive|StartAgents|LogFile)='

& $exe -V
& $exe -c $conf -t 'vfs.fs.size[C:,free]'

Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" |
    Select-Object DeviceID,
        @{Name='FreeGB';Expression={
            [math]::Round($_.FreeSpace / 1GB, 2)
        }},
        @{Name='TotalGB';Expression={
            [math]::Round($_.Size / 1GB, 2)
        }} |
    Format-Table

Write-Host "WINDOWS AGENT INSTALLED"
```

</details>

**Задание № 3 выполнено.**

## Вывод

Zabbix Server с PostgreSQL и Apache установлен. К серверу подключены три хоста: две виртуальные машины Linux и компьютер Windows. Поступление метрик от всех трёх хостов подтверждено. Выполнены задания № 1, № 2 и № 3 со звёздочкой.
