#!/usr/bin/env python3
"""Yükselecek listesine yeni giren hisseler için iPhone bildirimi.

Seans içinde 5 dakikada bir cron ile çalışır; CEMAPI'nin kendi önbelleğini okur
(http://127.0.0.1:8080/admin/api/mobile/bist?side=up), Yahoo'ya ayrıca gitmez.
Bir hisse aynı gün bir kez bildirilir.
"""
from __future__ import annotations

import json, os, sys, urllib.request
from datetime import datetime
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import apns  # noqa: E402

STATE = os.path.join(HERE, "up_seen.json")
URL = os.getenv("COPTC_LOCAL_BIST") or "http://127.0.0.1:8080/admin/api/mobile/bist?side=up"
TZ = ZoneInfo("Europe/Istanbul")


def main() -> int:
    now = datetime.now(TZ)
    if now.weekday() >= 5 or not (10 <= now.hour < 18 or (now.hour == 18 and now.minute <= 35)):
        return 0
    try:
        feed = json.loads(urllib.request.urlopen(URL, timeout=90).read()).get("scan") or {}
    except Exception as e:  # noqa: BLE001
        print("liste alınamadı", e, flush=True)
        return 1
    if feed.get("warming") or feed.get("session") is False:
        return 0
    rows = [r for r in (feed.get("rows") or []) if str(r.get("signal") or "AL").upper() == "AL"]
    day = now.date().isoformat()
    try:
        st = json.load(open(STATE, encoding="utf-8"))
    except Exception:
        st = {}
    first_run = st.get("day") != day
    if first_run:
        st = {"day": day, "seen": []}
    seen = set(st["seen"])
    new = [r for r in rows if str(r.get("symbol") or "").upper() not in seen]
    st["seen"] = sorted(seen | {str(r.get("symbol") or "").upper() for r in rows})
    json.dump(st, open(STATE, "w", encoding="utf-8"))
    if not new:
        return 0
    new.sort(key=lambda r: -int(r.get("quality") or 0))
    if len(new) == 1:
        r = new[0]
        title = f"Yükselecek: {r['symbol']}"
        body = (f"{r.get('price', '—')} TL · kalite {r.get('quality', 0)}/100 · "
                f"hedef {r.get('tp', '—')} · stop {r.get('sl', '—')}")
    else:
        title = f"Yükselecek listesine {len(new)} yeni hisse"
        body = ", ".join(f"{r['symbol']} ({r.get('quality', 0)})" for r in new[:8])
    n = apns.safe_send(title, body, kind="up", data={"tab": "bist", "side": "up"})
    print(f"{now:%H:%M} yeni {[r['symbol'] for r in new]} → {n} cihaz", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
