"""state/secrets/实例目录/锁：原子写、备份恢复、权限最小化。"""
import contextlib
try:
    import fcntl
except ImportError:  # Windows 本地测试无 fcntl；路由器 Linux 用文件锁
    fcntl = None
import json
import os
import shutil
import time

from util import DATA_ROOT, ETC_ROOT, INSTANCE_RE, QqError, now_iso, run

DATA_ROOT = DATA_ROOT
STATE_PATH = os.path.join(DATA_ROOT, "state.json")
SECRETS_PATH = os.path.join(DATA_ROOT, "secrets.json")
LOCK_PATH = os.path.join(DATA_ROOT, ".lock")
INSTANCES_DIR = os.path.join(DATA_ROOT, "instances")
BACKUPS_DIR = os.path.join(DATA_ROOT, "backups")


def ensure_dirs():
    # data 父目录需可被容器内非 root 用户穿越；密钥/备份文件本身 0600、备份目录 0700。
    for d, mode in ((DATA_ROOT, 0o755), (INSTANCES_DIR, 0o755), (BACKUPS_DIR, 0o700)):
        os.makedirs(d, mode=mode, exist_ok=True)
        try:
            os.chmod(d, mode)
        except OSError:
            pass
    os.makedirs(ETC_ROOT, exist_ok=True)


@contextlib.contextmanager
def locked():
    ensure_dirs()
    fd = os.open(LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        if fcntl is not None:
            fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            if fcntl is not None:
                fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _atomic_json(path, obj, mode=0o600):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    data = json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True).encode("utf-8") + b"\n"
    fd = os.open(tmp, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, mode)
    try:
        os.write(fd, data)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.replace(tmp, path)
    try:
        os.chmod(path, mode)
    except OSError:
        pass


def _read_json(path, default):
    if not os.path.exists(path):
        return default
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        raise QqError("E_STATE", f"状态文件损坏：{path}")


def load_state(recover=True):
    try:
        st = _read_json(STATE_PATH, None)
    except QqError:
        if not recover:
            raise
        bak = STATE_PATH + ".bak"
        if os.path.exists(bak):
            try:
                shutil.copy2(STATE_PATH, STATE_PATH + ".corrupt")
            except OSError:
                pass
            shutil.copy2(bak, STATE_PATH)
            return load_state(recover=False)
        raise
    if st is None:
        st = {"schemaVersion": 1, "revision": 0, "instances": {}}
    if not isinstance(st, dict) or not isinstance(st.get("instances"), dict):
        raise QqError("E_STATE", "state.json 结构不合法")
    if int(st.get("schemaVersion", 1)) > 1:
        raise QqError("E_STATE_VERSION", f"状态版本过新：{st.get('schemaVersion')}")
    st.setdefault("schemaVersion", 1)
    st.setdefault("revision", 0)
    return st


def save_state(st, operation=None, result="ok", msg=""):
    st["revision"] = int(st.get("revision", 0)) + 1
    st["updatedAt"] = now_iso()
    if operation:
        st["lastOperation"] = {"cmd": operation, "result": result, "msg": msg[:200], "ts": now_iso()}
    ensure_dirs()
    _atomic_json(STATE_PATH, st)
    # .bak 保留最近一次成功写入的合法状态（state.json 损坏时回退到它）。
    try:
        shutil.copy2(STATE_PATH, STATE_PATH + ".bak")
        os.chmod(STATE_PATH + ".bak", 0o600)
    except OSError:
        pass
    return st


def load_secrets():
    try:
        d = _read_json(SECRETS_PATH, {})
    except QqError:
        d = {}
    return d if isinstance(d, dict) else {}


def save_secrets(sec):
    _atomic_json(SECRETS_PATH, sec, 0o600)


def instance_dir(instance_id):
    if not INSTANCE_RE.match(instance_id or ""):
        raise QqError("E_BAD_ARG", f"实例名不合法：{instance_id}")
    return os.path.join(INSTANCES_DIR, instance_id)


def docker_ps_names():
    rc, out, _ = run(["docker", "ps", "-a", "--format", "{{.Names}}"], timeout=10)
    if rc != 0:
        return []
    return [x.strip() for x in out.splitlines() if x.strip()]
