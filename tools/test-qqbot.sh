#!/usr/bin/env bash
# QQBot 脚本包回归：纯本地、无需 Docker / 真机（用临时数据根与伪造 docker CLI）。
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY="${PYTHON:-python3}"
command -v "$PY" >/dev/null 2>&1 || PY=python
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GR_QQBOT_APP_ROOT="$ROOT/Ubuntuflie"
export GR_QQBOT_DATA_ROOT="$TMP/data"
export GR_QQBOT_ETC_ROOT="$TMP/etc"
export GR_QQBOT_LOG_DIR="$TMP/log"
export PYTHONPATH="$ROOT/Ubuntuflie/lib/qqbot"
"$PY" - <<'PY'
import json, os, sys
import catalog, store, backends, napcat

# --- catalog / compose ---
ms = catalog.load_manifests()
assert 'astrbot' in ms, ms.keys()
m = ms['astrbot']
c = catalog.validate_settings(m, {'webuiPort': 6185})
assert c['image'] == 'soulter/astrbot:v4.30.5'
y = backends.render_compose(c, m)
assert '6185:6185' in y and 'no-new-privileges' in y and 'grayrouter-qqbot-astrbot' in y
assert '172.17.0.1:6199' not in y and 'no-new-privileges:true' in y
c2 = catalog.validate_settings(m, {'hostMode': 'gateway'})
assert '172.17.0.1:6199:6199' in backends.render_compose(c2, m)
for bad in ({'webuiPort': 80}, {'instanceId': 'A_bad'}, {'imageTag': 'bad tag'}, {'hostMode': 'x'}):
    try:
        catalog.validate_settings(m, bad)
        raise AssertionError(f'应拒绝 {bad}')
    except Exception as e:
        assert getattr(e, 'code', '') == 'E_BAD_ARG', (bad, e)

# --- NapCat config mutation: preserve nb2/unknown fields, atomic, backup ---
raw = os.path.join(os.environ['GR_QQBOT_DATA_ROOT'], 'napcatcfg')
os.makedirs(raw, exist_ok=True)
f = os.path.join(raw, 'onebot11_1.json')
json.dump({'enableLocalFile2Url': False, 'network': {'websocketClients': [
    {'name': 'nb2', 'url': 'ws://172.17.0.1:8080/onebot/v11/ws', 'enable': True, 'token': '', 'debug': True},
], 'httpServers': [{'name': 'debug-http', 'port': 3000, 'enable': True}]}}, open(f, 'w'))
r = napcat.put_entry(f, 'astrbot', 'ws://grayrouter-qqbot-astrbot:6199/ws', 'tok123')
assert r['replaced'] is False and os.path.exists(r['backup'])
d = json.load(open(f)); cl = d['network']['websocketClients']
assert len(cl) == 2 and cl[0]['name'] == 'nb2' and cl[0]['debug'] is True and cl[1]['token'] == 'tok123'
assert d['network']['httpServers'][0]['port'] == 3000 and d['enableLocalFile2Url'] is False
assert napcat.status_entry(f, 'astrbot')['present'] is True
assert napcat.put_entry(f, 'astrbot', 'ws://grayrouter-qqbot-astrbot:6199/ws', 'tok456')['replaced'] is True
assert len(json.load(open(f))['network']['websocketClients']) == 2
assert napcat.remove_entry(f, 'astrbot')['removed'] and len(json.load(open(f))['network']['websocketClients']) == 1
# bad nested structures -> E_NAPCAT
b = os.path.join(raw, 'onebot11_2.json'); json.dump({'network': {'websocketClients': {}}}, open(b, 'w'))
try:
    napcat.put_entry(b, 'astrbot', 'ws://x:6199/ws', 't'); raise AssertionError('应拒绝非数组')
except Exception as e:
    assert getattr(e, 'code', '') == 'E_NAPCAT', e
# corrupt napcat json -> E_NAPCAT
open(b, 'w').write('{bad'); 
try:
    napcat.put_entry(b, 'astrbot', 'ws://x:6199/ws', 't'); raise AssertionError('应拒绝坏 JSON')
except Exception as e:
    assert getattr(e, 'code', '') == 'E_NAPCAT', e

# --- state atomic + corrupt fallback ---
st = store.load_state(); st['instances']['astrbot'] = {'image': 'x'}; store.save_state(st, 'test', 'ok', '')
assert store.load_state()['revision'] == 1
open(store.STATE_PATH, 'w').write('{bad')
assert store.load_state()['revision'] == 1  # 从 .bak 恢复

# --- AstrBot summary whitelist/no secret ---
dd = os.path.join(os.environ['GR_QQBOT_DATA_ROOT'], 'd'); os.makedirs(dd, exist_ok=True)
json.dump({'config_version': 6,
 'provider': [{'id': 'p1', 'type': 'openai', 'api_base': 'http://x', 'model': 'm', 'key': ['sk-SECRET']}],
 'platform': [{'id': 'qq', 'type': 'aiocqhttp', 'enable': True, 'token': 't'}],
 'provider_settings': {'enable': True},
 'platform_settings': {'enable_id_white_list': True, 'id_whitelist': ['a', 'b']}},
 open(os.path.join(dd, 'cmd_config.json'), 'w'))
s = backends.summary_astrbot(dd)
assert 'sk-SECRET' not in json.dumps(s) and s['whiteListCount'] == 2 and len(s['providers']) == 1 and 'token' not in s['platforms'][0]
# missing/invalid summary -> None
assert backends.summary_astrbot(os.path.join(dd, 'none')) is None
open(os.path.join(dd, 'cmd_config.json'), 'w').write('{bad')
assert backends.summary_astrbot(dd) is None

# --- version rule ---
sys.path.insert(0, os.path.join(os.environ['GR_QQBOT_APP_ROOT'], '..', 'tools'))
sys.path.insert(0, os.path.join(os.environ['GR_QQBOT_APP_ROOT'], 'lib'))
import check_versions
assert check_versions.version_format_error('27.1.1.0') is None
assert check_versions.version_format_error('27.1.1.10') is not None
import scriptpack
assert scriptpack._is_deployed_payload('lib/qqbot/manifests/astrbot.json')
assert scriptpack._is_deployed_payload('lib/qqbot/cli.py')
assert not scriptpack._is_deployed_payload('lib/qqbot/__pycache__/cli.pyc')
assert not scriptpack._is_deployed_payload('etc/config.json')
d = scriptpack._managed_destinations(__import__('pathlib').Path('/'))
print('QQBOT_SCRIPT_SMOKE_OK')
PY
