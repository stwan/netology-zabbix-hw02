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
