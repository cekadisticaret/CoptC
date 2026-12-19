#!/usr/bin/env python3
"""Kripto scalp uyarıları (1 dk) için iPhone bildirimi.

Her dakika cron ile çalışır; CEMAPI'nin kendi taramasını okur
(http://127.0.0.1:8080/admin/api/mobile/crypto-gainers), Binance'e ayrıca gitmez.
Aynı coin + yön 60 dakika içinde bir kez bildirilir.
"""
from __future__ import annotations

import json, os, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import apns  # noqa: E402

STATE = os.path.join(HERE, "crypto_seen.json")
URL = os.getenv("COPTC_LOCAL_CRYPTO") or "http://127.0.0.1:8080/admin/api/mobile/crypto-gainers?side=up"
TTL = int(os.getenv("COPTC_CRYPTO_PUSH_TTL") or "3600")


def _px(v) -> str:
    try:
        v = float(v)
    except (TypeError, ValueError):
        return "—"
    return f"{v:.4f}" if v >= 1 else f"{v:.6f}"


def main() -> int:
    try:
        feed = json.loads(urllib.request.urlopen(URL, timeout=50).read())
    except Exception as e:  # noqa: BLE001
        print("liste alınamadı", e, flush=True)
        return 1
    alerts = (feed.get("scalp") or {}).get("alerts") or []
    if not alerts:
        return 0
    now = time.time()
    try:
        seen = json.load(open(STATE, encoding="utf-8"))
    except Exception:
        seen = {}
    seen = {k: t for k, t in seen.items() if now - float(t) < TTL}
    sent = 0
    for a in alerts[:5]:
        kind = str(a.get("alert_kind") or a.get("alertKind") or a.get("band") or "").lower()
        long_ = kind == "al" or str(a.get("signal") or "").upper() == "AL"
        sym = str(a.get("symbol") or "")
        base = str(a.get("base") or sym.replace("USDT", ""))
        key = f"{sym}:{'AL' if long_ else 'SAT'}"
        if not sym or key in seen:
            continue
        seen[key] = now
        title = f"Kripto scalp: {base} {'AL' if long_ else 'SAT'}"
        body = f"Kalite {a.get('quality', 0)}/100 · TP {_px(a.get('tp'))} · SL {_px(a.get('sl'))}"
        sent += apns.safe_send(title, body, kind="crypto", data={"tab": "crypto"})
        print(time.strftime("%H:%M"), key, flush=True)
    json.dump(seen, open(STATE, "w", encoding="utf-8"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
