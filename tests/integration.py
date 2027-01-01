"""Run against a fresh, standalone Docker Compose stack. Uses only Python 3 stdlib."""
import base64
import concurrent.futures
import json
import os
import time
import urllib.request
from urllib.error import HTTPError, URLError
from uuid import uuid4


BASE = 'http://127.0.0.1:8081'
USER = 'operator'


def call(path, body=None, key=None, expected=200, user=USER, password=None):
    password = password or os.getenv("DEMO_PASSWORD", "demo1234")
    auth = base64.b64encode(f"{user}:{password}".encode()).decode()
    req = urllib.request.Request(BASE + path, headers={
        "Content-Type": "application/json", "Authorization": "Basic " + auth
    }, data=None if body is None else json.dumps(body).encode())
    if key:
        req.add_header("Idempotency-Key", str(key))
    try:
        response = urllib.request.urlopen(req, timeout=15)
    except HTTPError as error:
        response = error
    with response:
        data = response.read()
        assert response.status == expected, (path, response.status, data)
        return json.loads(data) if expected == 200 else None


def ready():
    for _ in range(60):
        try:
            if call("/actuator/health")["status"] == "UP":
                return
        except (AssertionError, URLError, ConnectionError):
            pass
        time.sleep(1)
    raise RuntimeError("Application not ready")


def race(fn, count):
    with concurrent.futures.ThreadPoolExecutor(count) as pool:
        return list(pool.map(fn, range(count)))


ready()
path = "/api/transfers"
body = dict(fromAccount="100001", toAccount="100002", amount=125000)
balances = lambda: [a["balance"] for a in call("/api/accounts")]
start = balances()
key = uuid4()
call(path, body, expected=400)
call(path, dict(body, amount=1.1), uuid4(), 400)
call(path, dict(body, amount=0), uuid4(), 400)
call(path, dict(body, toAccount="100001"), uuid4(), 400)
call(path, dict(body, toAccount="999999"), uuid4(), 404)
call(path, body, key, 401, password="wrong")
replays = race(lambda _: call(path, body, key), 8)
assert all(x == replays[0] and x["status"] == "POSTED" for x in replays)
assert balances() == [start[0]-125000, start[1]+125000, start[2]]
call(path, dict(body, amount=300), key, 409)
entries = call(f"{path}/{key}/entries")
assert [x["delta"] for x in entries] == [-125000, 125000]
blocked = call(path, dict(body, amount=25000000), uuid4())
assert blocked["status"] == "BLOCKED"
assert call(path + "/" + blocked["id"] + "/entries") == []
# Exactly one request can spend the entire remaining balance.
spend = dict(body, amount=balances()[0])
states = race(lambda _: call(path, spend, uuid4())["status"], 5)
assert states.count("POSTED") == 1 and states.count("INSUFFICIENT") == 4
assert balances() == [0, start[0]+start[1], start[2]]
print("Arus OK: validation, auth, idempotency, double entry, blocking and concurrent spending")
