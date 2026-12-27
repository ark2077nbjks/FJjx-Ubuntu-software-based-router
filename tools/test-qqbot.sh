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

# --- AstrBot 驱动：适配器自动补建/复用、名单 QQ<->UMO 映射、通用 sections ---
import astrbot_driver as drv
assert m.get('driver') == 'astrbot'
base_cfg = {'config_version': 6, 'platform': [], 'admins_id': ['astrbot'],
            'platform_settings': {'enable_id_white_list': True, 'id_whitelist': [], 'id_blacklist': []}}
r = drv.ensure_adapter(base_cfg, desired_port=6199, desired_token='tok-a')
assert r['changed'] and r['ingress']['created'] and r['ingress']['adapterId'] == 'grayrouter-onebot'
ent = r['config']['platform'][0]
assert ent == {'id': 'grayrouter-onebot', 'type': 'aiocqhttp', 'enable': True,
               'ws_reverse_host': '0.0.0.0', 'ws_reverse_port': 6199, 'ws_reverse_token': 'tok-a'}
assert base_cfg['platform'] == []  # 不修改入参
r = drv.ensure_adapter({'platform': [{'id': 'myqq', 'type': 'aiocqhttp', 'enable': False,
                                      'ws_reverse_host': '127.0.0.1', 'ws_reverse_port': 6299,
                                      'ws_reverse_token': ''}], 'admins_id': ['astrbot']},
                       desired_port=6199, desired_token='tok-b')
ing = r['ingress']
assert r['changed'] and not ing['created'] and ing['adapterId'] == 'myqq' and ing['port'] == 6299
assert ing['host'] == '0.0.0.0' and ing['token'] == 'tok-b' and r['config']['platform'][0]['enable'] is True
r = drv.ensure_adapter({'platform': [{'id': 'myqq', 'type': 'aiocqhttp', 'enable': True, 'ws_reverse_host': '0.0.0.0',
                                      'ws_reverse_port': 6199, 'ws_reverse_token': 'keep-token'}]},
                       desired_port=6199, desired_token='tok-new')
assert not r['changed'] and r['ingress']['token'] == 'keep-token'
# 网关模式强制端口对齐
r = drv.ensure_adapter({'platform': [{'id': 'myqq', 'type': 'aiocqhttp', 'enable': True, 'ws_reverse_host': '0.0.0.0',
                                      'ws_reverse_port': 6299, 'ws_reverse_token': 'keep'}]},
                       desired_port=6199, desired_token='x', force_port=True)
assert r['changed'] and r['config']['platform'][0]['ws_reverse_port'] == 6199
# 适配器 id 与已有其他平台冲突时自动改名
r = drv.ensure_adapter({'platform': [{'id': 'grayrouter-onebot', 'type': 'telegram', 'enable': True}]}, desired_token='t')
assert r['ingress']['adapterId'] == 'grayrouter-onebot-2'

cfg_acc = {
    'admins_id': ['astrbot'],
    'platform': [{'id': 'qq1', 'type': 'aiocqhttp', 'enable': True, 'ws_reverse_host': '0.0.0.0',
                  'ws_reverse_port': 6199, 'ws_reverse_token': 't'}],
    'platform_settings': {'enable_id_white_list': True, 'id_blacklist': ['x'],
                          'id_whitelist': ['qq1:FriendMessage:123456', '987654321', 'qq1:GroupMessage:55555',
                                           'telegram:FriendMessage:999']},
}
a = drv.build_access(cfg_acc)
af = {f['key']: f['value'] for f in a['fields']}
assert af['admins'] == [] and af['privateWhitelist'] == ['123456'] and af['groupWhitelist'] == ['987654321', '55555']
assert a['unknownWhitelistCount'] == 1 and a['adminUnset'] is True
assert 'prefixed' not in json.dumps(af)  # 页面只拿纯号码
ra = drv.apply_access(cfg_acc, {'admins': ['111111'], 'privateWhitelist': ['123456', '222222'], 'groupWhitelist': ['999999']})
wl = ra['config']['platform_settings']['id_whitelist']
assert ra['changed'] and wl == ['qq1:FriendMessage:123456', 'qq1:FriendMessage:222222', '999999', 'telegram:FriendMessage:999']
assert ra['config']['admins_id'] == ['111111'] and ra['config']['platform_settings']['id_blacklist'] == ['x']
ra2 = drv.apply_access(ra['config'], {'admins': [], 'privateWhitelist': [], 'groupWhitelist': []})
assert ra2['changed'] and ra2['config']['admins_id'] == ['astrbot']
assert ra2['config']['platform_settings']['id_whitelist'] == ['telegram:FriendMessage:999']
assert drv.apply_access(ra2['config'], {'admins': [], 'privateWhitelist': [], 'groupWhitelist': []})['changed'] is False
norm = backends._normalize_access_params(drv, {'admins': '11111\n22222,11111', 'privateWhitelist': ['33333'], 'groupWhitelist': []})
assert norm['admins'] == ['11111', '22222'] and norm['privateWhitelist'] == ['33333']
for badp in ({'admins': '12a'}, {'unknownKey': []}, {'admins': ['123']}):
    try:
        backends._normalize_access_params(drv, badp); raise AssertionError(f'应拒绝 {badp}')
    except Exception as e:
        assert getattr(e, 'code', '') == 'E_BAD_ARG', (badp, e)
# summary sections 不含密钥/token 明文
sum_cfg = dict(cfg_acc)
sum_cfg['provider'] = [{'id': 'p1', 'type': 'openai', 'model': 'm', 'api_base': 'http://x', 'key': ['sk-SECRET']}]
sm = drv.summary_from_config(sum_cfg)
assert 'sk-SECRET' not in json.dumps(sm) and 'keep' not in json.dumps(sm)
assert sm['sections'] and any(x['id'] == 'access' for x in sm['sections'])

# --- NapCat 账号解析与受管条目迁移/回滚（保留 nb2/其他配置）---
import glob
migdir = os.path.join(os.environ['GR_QQBOT_DATA_ROOT'], 'mig'); os.makedirs(migdir, exist_ok=True)
def wfile(qq, clients):
    p = os.path.join(migdir, f'onebot11_{qq}.json')
    json.dump({'enableLocalFile2Url': False, 'network': {'websocketClients': clients, 'httpServers': [{'port': 3000}]}}, open(p, 'w'))
    return p
f111 = wfile('11111', [{'name': 'nb2', 'url': 'ws://keep/ws', 'enable': True, 'debug': True},
                     {'name': 'grayrouter-astrbot', 'url': 'ws://old/ws', 'enable': True, 'token': 'oldtok'}])
f222 = wfile('22222', [{'name': 'nb2', 'url': 'ws://keep222/ws', 'enable': True}])
mdisc = {'configDir': migdir, 'files': sorted(glob.glob(os.path.join(migdir, 'onebot11_*.json')))}
assert [x['qq'] for x in napcat.account_list(mdisc)] == ['11111', '22222']
mig = napcat.migrate_entry(mdisc, '22222', 'astrbot', 'ws://new/ws', 'newtok')
assert mig['created'] is False and mig['target'] == f222 and len(mig['changes']) == 2
cl111 = json.load(open(f111))['network']['websocketClients']; cl222 = json.load(open(f222))['network']['websocketClients']
assert [c['name'] for c in cl111] == ['nb2'] and cl111[0]['debug'] is True
assert [c['name'] for c in cl222] == ['nb2', 'grayrouter-astrbot'] and cl222[1]['token'] == 'newtok' and cl222[0]['url'] == 'ws://keep222/ws'
assert all(os.path.exists(ch['backup']) for ch in mig['changes'])
# 新 QQ（NapCat 还没生成配置）：自动建空配置（不带入 nb2），完成后可回滚
mig2 = napcat.migrate_entry(mdisc, '33333', 'astrbot', 'ws://new2/ws', 'tok2')
f333 = os.path.join(migdir, 'onebot11_33333.json')
assert mig2['created'] is True and os.path.isfile(f333)
d333 = json.load(open(f333))
assert [c['name'] for c in d333['network']['websocketClients']] == ['grayrouter-astrbot'] and d333['network']['websocketClients'][0]['url'] == 'ws://new2/ws'
assert all(k in d333['network'] for k in napcat.NETWORK_KEYS) and 'enableLocalFile2Url' in d333
assert [c['name'] for c in json.load(open(f222))['network']['websocketClients']] == ['nb2']  # 旧账号里的受管条目已迁走
napcat.rollback_changes(mig2['changes'])
assert [c['name'] for c in json.load(open(f222))['network']['websocketClients']] == ['nb2', 'grayrouter-astrbot']
assert json.load(open(f333))['network']['websocketClients'] == []
assert json.load(open(f222))['network']['websocketClients'][1]['token'] == 'newtok'
# 非法 QQ 号
try:
    napcat.ensure_account_file(mdisc, 'abc'); raise AssertionError('应拒绝非数字 QQ')
except Exception as e:
    assert getattr(e, 'code', '') == 'E_NAPCAT', e

# --- version rule ---
sys.path.insert(0, os.path.join(os.environ['GR_QQBOT_APP_ROOT'], '..', 'tools'))
sys.path.insert(0, os.path.join(os.environ['GR_QQBOT_APP_ROOT'], 'lib'))
import check_versions
assert check_versions.version_format_error('27.1.1.0') is None
assert check_versions.version_format_error('27.1.1.10') is not None
import scriptpack
assert scriptpack._is_deployed_payload('lib/qqbot/manifests/astrbot.json')
assert scriptpack._is_deployed_payload('lib/qqbot/cli.py')
assert scriptpack._is_deployed_payload('lib/qqbot/astrbot_driver.py')
assert not scriptpack._is_deployed_payload('lib/qqbot/__pycache__/cli.pyc')
assert not scriptpack._is_deployed_payload('etc/config.json')
d = scriptpack._managed_destinations(__import__('pathlib').Path('/'))
print('QQBOT_SCRIPT_SMOKE_OK')
PY
