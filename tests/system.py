"""Start with fresh accounts. Exercise both services via their public REST contracts."""
from uuid import uuid4
from urllib.request import Request, urlopen
from urllib.error import URLError
import base64
import os
import json
import time


def call(port, path, body=None, key=None):
    name = 'operator' if port == 8081 else 'analyst'
    auth = name + ':' + os.getenv('DEMO_PASSWORD', 'demo1234')
    req = Request(f'http://127.0.0.1:{port}/{path}', headers={
        'Content-Type': 'application/json',
        'Authorization': 'Basic ' + base64.b64encode(auth.encode()).decode()
    }, data=json.dumps(body).encode() if body else None)
    if key:
        req.add_header('Idempotency-Key', key)
    with urlopen(req, timeout=10) as response:
        return json.load(response)


def balances():
    return [a['balance'] for a in call(8081, 'api/accounts')]


for port in (8081, 8082):
    for _ in range(60):
        try:
            if call(port, 'actuator/health')['status'] == 'UP':
                break
        except (URLError, ConnectionError):
            pass
        time.sleep(1)
    else:
        raise RuntimeError(f'Startup timeout on {port}')

for outcome, status in [('BLOCK', 'BLOCKED'), ('ALLOW', 'POSTED')]:
    key = str(uuid4())
    payload = dict(fromAccount='100001', toAccount='100002', amount=5000000)
    before = balances()
    url = 'api/transfers'
    assert call(8081, url, payload, key)['status'] == 'REVIEW'
    assert balances() == before
    case = 'api/checks/' + key
    assert call(8082, case)['reason'] == 'HIGH_AMOUNT'
    call(8082, case+'/review', dict(outcome=outcome, note='Simulasi verifikasi'))
    assert balances() == before
    for _ in range(2):
        assert call(8081, url, payload, key)['status'] == status
    delta = payload['amount'] if status == 'POSTED' else 0
    assert balances() == [before[0]-delta, before[1]+delta, before[2]]
    entries = call(8081, url+'/'+key+'/entries')
    assert [e['delta'] for e in entries] == ([-delta, delta] if delta else [])
    print('REVIEW ->', outcome, '->', status, 'OK')
