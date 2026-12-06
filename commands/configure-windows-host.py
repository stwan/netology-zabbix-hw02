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
