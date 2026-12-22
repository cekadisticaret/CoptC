#!/usr/bin/env python3
"""Tek seferlik: kağıt kasayı 100.000 → 200.000 TL yap, eksik pozisyonları 20.000 TL'ye tamamlama emri ver.

  python3 kasa_200k.py           # yalnız göster
  python3 kasa_200k.py --yaz     # yedekle ve uygula (ikinci kez çalışmaz)
"""
import fcntl, json, os, shutil, sys

import job

EK = 100_000.0


def migrate(p: dict) -> dict:
    if p["start_cash"] != 100_000.0:
        raise SystemExit(f"start_cash {p['start_cash']} — beklenen 100000, değişiklik yapılmadı")
    p = json.loads(json.dumps(p))
    p["start_cash"] += EK
    p["cash"] = round(p["cash"] + EK, 2)
    p["cash_added"] = [{"date": job.now().date().isoformat(), "amount": EK}]
    busy = {o["symbol"] for o in p["pending"]}
    p["pending"] += [{"side": "AL", "symbol": s, "signal_date": job.now().date().isoformat(), "topup": True}
                     for s, x in sorted(p["positions"].items()) if s not in busy and x["cost"] < job.SLOT_TL * 0.95]
    return p


if __name__ == "__main__":
    # job.py ile aynı kilit: 10:15 / 18:40 işi yazarken araya girilmez
    with open(os.path.join(job.HERE, ".lock"), "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        with open(job.PAPER) as f:
            new = migrate(json.load(f))
        print(json.dumps(new, ensure_ascii=False, indent=1))
        if "--yaz" in sys.argv:
            bak = job.PAPER + ".once-200k"
            shutil.copy2(job.PAPER, bak)
            job._dump(job.PAPER, new)
            print("yazıldı; yedek:", bak)
