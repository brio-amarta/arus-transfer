"""Local kind only. A request is submitted to both Arus replicas and reviewed via Waspada."""
import base64
import json
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from urllib.request import Request, urlopen
from uuid import uuid4


def kube(*args):
    return subprocess.check_output(["kubectl", "--context=kind-brio-portfolio", "-n", "banking", *args])


def pods(app):
    items = json.loads(kube("get", "pod", "-l", f"app={app}", "-o", "json"))["items"]
    result = [p["metadata"]["name"] for p in items if not p["metadata"].get("deletionTimestamp")
              and any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"]["conditions"])]
    assert len(result) == 2, (app, result)
    return result


def connect(stack, pod, user, password):
    proc = stack.enter_context(subprocess.Popen(
        ["kubectl", "--context=kind-brio-portfolio", "-n", "banking", "port-forward",
         "--address=127.0.0.1", "pod/" + pod, ":8080"],
        stdout=subprocess.PIPE, text=True))
    stack.callback(proc.terminate)
    line = proc.stdout.readline()
    port = re.search(r"127\.0\.0\.1:(\d+)", line)
    if not port:
        raise RuntimeError("Port forwarding failed: " + line)
    host = "http://127.0.0.1:" + port[1]
    token = base64.b64encode(user.encode() + b":" + password).decode()

    def call(path, body=None, key=None):
        headers = {"Authorization": "Basic " + token, "Content-Type": "application/json"}
        if key:
            headers["Idempotency-Key"] = key
        req = Request(host + path, data=json.dumps(body).encode() if body else None, headers=headers)
        with urlopen(req, timeout=15) as response:
            return json.load(response)

    assert call("/actuator/health/readiness")["status"] == "UP"
    return call


def main():
    password = base64.b64decode(kube("get", "secret", "banking-credentials", "-o", "jsonpath={.data.demo}"))
    with ExitStack() as stack:
        arus = [connect(stack, pod, "operator", password) for pod in pods("arus")]
        risk = [connect(stack, pod, "analyst", password) for pod in pods("waspada")]
        print("Readiness OK: 2 Arus + 2 Waspada")
        accounts = sorted(arus[0]("/api/accounts"), key=lambda a: -a["balance"])
        source, target = accounts[0], accounts[-1]
        path = "/api/transfers"
        payment = dict(fromAccount=source["number"], toAccount=target["number"], amount=5_000_000)
        key = str(uuid4())
        case = "/api/checks/" + key
        assert arus[0](path, payment, key)["status"] == "REVIEW", "Wait 60s for the velocity window"
        assert risk[0](case)["decision"] == "REVIEW"
        assert arus[1](path + "/" + key + "/entries") == []
        risk[1](case + "/review", dict(outcome="ALLOW", note="Kubernetes cross-replica check"))
        assert risk[0](case)["decision"] == "ALLOW"
        with ThreadPoolExecutor(8) as pool:
            results = list(pool.map(lambda i: arus[i % 2](path, payment, key), range(8)))
        assert all(t["status"] == "POSTED" and t["id"] == key for t in results)
        for replica in arus:
            journal = replica(path + "/" + key + "/entries")
            assert [entry["delta"] for entry in journal] == [-5_000_000, 5_000_000]
            after = {a["number"]: a["balance"] for a in replica("/api/accounts")}
            assert after[source["number"]] == source["balance"] - 5_000_000
            assert after[target["number"]] == target["balance"] + 5_000_000
            assert sum(after.values()) == sum(a["balance"] for a in accounts)
        print("REVIEW -> ALLOW -> POSTED OK: 8 retries across 2 pods, one journal pair, total IDR", sum(after.values()))


if __name__ == "__main__":
    main()
