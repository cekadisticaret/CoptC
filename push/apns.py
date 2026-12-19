#!/usr/bin/env python3
"""CoptC iPhone bildirimleri (APNs, token tabanlı .p8 anahtar).

Ayarlar (CEMAPI/.env):
  APNS_KEY_PATH   /root/secrets/AuthKey_XXXX.p8
  APNS_KEY_ID     anahtar kimliği (10 karakter)
  APNS_TEAM_ID    Apple ekip kimliği (10 karakter)
  APNS_TOPIC      tr.deadella.coptc (varsayılan)

  python3 apns.py test "mesaj"   # kayıtlı tüm cihazlara deneme bildirimi
  python3 apns.py devices        # kayıtlı cihaz sayısı
"""
from __future__ import annotations

import base64, fcntl, json, os, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DEVICES = os.path.join(HERE, "devices.json")
LOG = os.path.join(HERE, "sent.log")
_jwt = {"t": 0.0, "v": ""}


def _load_env() -> None:
    path = os.path.join(ROOT, ".env")
    if not os.path.isfile(path):
        return
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, _, v = line.partition("=")
                os.environ.setdefault(k.strip(), v.strip().strip('"'))


_load_env()


def _cfg():
    return (os.getenv("APNS_KEY_PATH") or "", os.getenv("APNS_KEY_ID") or "",
            os.getenv("APNS_TEAM_ID") or "", os.getenv("APNS_TOPIC") or "tr.deadella.coptc")


def configured() -> bool:
    path, kid, team, _ = _cfg()
    return bool(path and kid and team and os.path.isfile(path))


def _b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _token() -> str:
    if _jwt["v"] and time.time() - _jwt["t"] < 40 * 60:
        return _jwt["v"]
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    path, kid, team, _ = _cfg()
    with open(path, "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password=None)
    now = int(time.time())
    head = _b64(json.dumps({"alg": "ES256", "kid": kid}).encode())
    body = _b64(json.dumps({"iss": team, "iat": now}).encode())
    der = key.sign(f"{head}.{body}".encode(), ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    sig = _b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
    _jwt.update(t=time.time(), v=f"{head}.{body}.{sig}")
    return _jwt["v"]


# ── cihaz kaydı ────────────────────────────────────────────────

def _devices_rw(fn):
    os.makedirs(HERE, exist_ok=True)
    with open(DEVICES + ".lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        try:
            with open(DEVICES, encoding="utf-8") as f:
                data = json.load(f)
        except Exception:
            data = {}
        out = fn(data)
        tmp = DEVICES + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, DEVICES)
        return out


def register(token: str, env: str = "production", prefs: dict | None = None) -> bool:
    token = "".join(c for c in (token or "") if c in "0123456789abcdefABCDEF").lower()
    if not (32 <= len(token) <= 200):
        return False
    env = "sandbox" if env == "sandbox" else "production"

    def up(d):
        cur = d.get(token) or {"added": int(time.time())}
        cur.update(env=env, seen=int(time.time()))
        if isinstance(prefs, dict):
            cur["prefs"] = {k: bool(v) for k, v in prefs.items() if k in ("trend", "up", "crypto", "agent", "spot")}
        d[token] = cur
    _devices_rw(up)
    return True


def devices() -> dict:
    try:
        with open(DEVICES, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def _log(line: str) -> None:
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + line + "\n")
    except Exception:
        pass


# ── gönderim ───────────────────────────────────────────────────

def send_all(title: str, body: str, *, kind: str = "", data: dict | None = None) -> int:
    """Kayıtlı tüm cihazlara gönder; gönderilen sayısını döndür. kind: trend | up | crypto."""
    devs = devices()
    if not devs:
        _log(f"cihaz yok · {title}")
        return 0
    if not configured():
        _log(f"APNs ayarlı değil · {title}")
        return 0
    import httpx
    _, _, _, topic = _cfg()
    payload = {"aps": {"alert": {"title": title, "body": body}, "sound": "default"}}
    if kind:
        payload["kind"] = kind
    if data:
        payload.update(data)
    headers = {"authorization": f"bearer {_token()}", "apns-topic": topic,
               "apns-push-type": "alert", "apns-priority": "10"}
    sent, dead = 0, []
    with httpx.Client(http2=True, timeout=15) as cli:
        for tok, info in devs.items():
            if kind and (info.get("prefs") or {}).get(kind) is False:
                continue
            host = "api.sandbox.push.apple.com" if info.get("env") == "sandbox" else "api.push.apple.com"
            try:
                r = cli.post(f"https://{host}/3/device/{tok}", json=payload, headers=headers)
            except Exception as e:  # noqa: BLE001
                _log(f"hata {tok[:8]} {e}")
                continue
            if r.status_code == 200:
                sent += 1
            else:
                reason = ""
                try:
                    reason = r.json().get("reason", "")
                except Exception:
                    pass
                _log(f"red {tok[:8]} {r.status_code} {reason}")
                if r.status_code == 410 or reason in ("BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"):
                    dead.append(tok)
    if dead:
        _devices_rw(lambda d: [d.pop(t, None) for t in dead])
    _log(f"gönderildi {sent}/{len(devs)} · {title} · {body[:80]}")
    return sent


def safe_send(title: str, body: str, **kw) -> int:
    """Çağıran işi asla bozmayan gönderim."""
    try:
        return send_all(title, body, **kw)
    except Exception as e:  # noqa: BLE001
        _log(f"safe_send hata {e}")
        return 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "devices"
    if cmd == "test":
        msg = sys.argv[2] if len(sys.argv) > 2 else "Deneme bildirimi"
        print("ayarlı" if configured() else "APNs ayarlı değil", "· gönderilen:", send_all("CoptC", msg))
    else:
        d = devices()
        print(f"{len(d)} cihaz · APNs {'ayarlı' if configured() else 'ayarlı değil'}")
