#!/usr/bin/env python3
"""Kripto Ajan · Kaldıraçsız (Kripto Trend) kağıt portföy işi, 100.000 USDT, yalnız LONG.

  python3 job.py daily    # her gün 00:02 UTC (03:02 TSİ): Binance günlük veri → AL/SAT → kağıt defter
  python3 job.py watch    # saatte bir: canlı fiyatla portföy değeri
  python3 job.py status   # özet (API ile aynı)

Kurallar spot_core.py'de (kripto_trend.py'nin birebir kopyası). Dosyalar: data/*.csv, kagit.json
"""
from __future__ import annotations

import fcntl, json, os, sys, urllib.request
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
DATA = os.path.join(HERE, "data")
STATE = os.path.join(HERE, "kagit.json")
SERMAYE = 100_000.0


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def load() -> dict:
    try:
        with open(STATE, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {"nakit": SERMAYE, "poz": {}, "defter": [], "son": None}


def save(st: dict) -> None:
    tmp = STATE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    os.replace(tmp, STATE)


def _notify(title: str, body: str) -> None:
    try:
        sys.path.insert(0, os.path.join(os.path.dirname(HERE), "push"))
        import apns
        apns.safe_send(title, body, kind="spot", data={"tab": "crypto-agent", "side": "spot"})
    except Exception as e:  # noqa: BLE001
        print("bildirim gönderilemedi", e, flush=True)


def _fmt(x, d=2) -> str:
    return f"{float(x):,.{d}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def live_prices() -> dict:
    """Binance perp mark fiyatları, base adına göre (1000PEPE → PEPE, /1000)."""
    try:
        u = "https://fapi.binance.com/fapi/v1/premiumIndex"
        j = json.loads(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=20).read())
    except Exception as e:  # noqa: BLE001
        print("fiyat alınamadı", e, flush=True)
        return {}
    out = {}
    for r in j:
        s = r.get("symbol", "")
        if not s.endswith("USDT"):
            continue
        b, px = s[:-4], float(r.get("markPrice") or 0)
        if b.startswith("1000"):
            b, px = b[4:], px / 1000
        if px > 0:
            out.setdefault(b, px)
    return out


def _mark(st: dict, prices: dict) -> None:
    deger = st.get("nakit", SERMAYE)
    for c, p in (st.get("poz") or {}).items():
        px = prices.get(c) or p.get("son_fiyat") or p["giris"]
        p["son_fiyat"] = round(px, 8)
        p["deger"] = round(p["adet"] * px, 2)
        p["kar_pct"] = round((px / p["giris"] - 1) * 100, 2)
        deger += p["adet"] * px
    st["deger"] = round(deger, 2)
    st["fiyat_at"] = _now()


def run_daily() -> None:
    import spot_core as core
    core.fetch_binance(DATA)
    C, V = core.load(DATA)
    W, A, R, btc_ok = core.weights(C, V)
    T = W + A
    st_path_before = load()
    n_before = len(st_path_before.get("defter") or [])
    st = core.paper(STATE, T.iloc[-1].to_dict(), C)
    core_info = {}
    for c in core.CORE:
        s = float(C[c].rolling(core.CORE_SMA).mean().iloc[-1])
        core_info[c] = {"kapanis": round(float(C[c].iloc[-1]), 2), "sma50": round(s, 2),
                        "durum": "TUT" if W[c].iloc[-1] > 0 else "NAKİT"}
    st["cekirdek"] = core_info
    st["btc_izin"] = bool(btc_ok.iloc[-1])
    st["btc_sma100"] = round(float(C["BTC"].rolling(core.BTC_SMA).mean().iloc[-1]), 2)
    st["gunluk_at"] = _now()
    for t in (st.get("defter") or [])[n_before:]:
        if t["islem"] == "AL":
            _notify(f"Kaldıraçsız: {t['coin']} alındı", f"{_fmt(t['usdt'], 0)} USDT · fiyat {_fmt(t['fiyat'], 4)}")
        else:
            _notify(f"Kaldıraçsız: {t['coin']} satıldı", f"Fiyat {_fmt(t['fiyat'], 4)} · {t.get('kar_%', 0):+.2f}%")
    _mark(st, live_prices())
    save(st)
    print(f"{_now()} değer {st['deger']} nakit {round(st['nakit'], 2)} poz {list(st['poz'])} BTC izni {st['btc_izin']}", flush=True)


def run_watch() -> None:
    st = load()
    _mark(st, live_prices())
    save(st)


def summary() -> dict:
    st = load()
    deger = float(st.get("deger", st.get("nakit", SERMAYE)))
    poz = [{"coin": c, **p} for c, p in (st.get("poz") or {}).items()]
    poz.sort(key=lambda p: -float(p.get("deger", 0)))
    defter = st.get("defter") or []
    satis = [t for t in defter if t["islem"] == "SAT"]
    win = [t for t in satis if t.get("kar_%", 0) > 0]
    yatirim = sum(float(p.get("deger", 0)) for p in poz)
    return {
        "ok": True, "algo": "Kripto Trend (kaldıraçsız)", "baslangic_kasa": SERMAYE,
        "deger": round(deger, 2), "nakit": round(float(st.get("nakit", SERMAYE)), 2),
        "yatirim": round(yatirim, 2), "doluluk_pct": round(yatirim / deger * 100, 1) if deger else 0,
        "pnl": round(deger - SERMAYE, 2), "pnl_pct": round((deger - SERMAYE) / SERMAYE * 100, 2),
        "poz": poz, "defter": list(reversed(defter))[:80], "satis_n": len(satis),
        "isabet": round(len(win) / len(satis) * 100, 1) if satis else None,
        "cekirdek": st.get("cekirdek") or {}, "btc_izin": st.get("btc_izin"),
        "btc_sma100": st.get("btc_sma100"), "son_bar": st.get("son"),
        "gunluk_at": st.get("gunluk_at"), "fiyat_at": st.get("fiyat_at"),
        "kurallar": "%50 çekirdek: BTC/ETH (%25'er) günlük kapanış SMA50 üstünde tut, altında sat · "
                    "%50 kırılım: en likit 20 coin, 50 gün zirvesi kırılımı + BTC>SMA100, 10 slot × %5, "
                    "çıkış 10 gün dibinin altı · kaldıraçsız, yalnız alım",
    }


def _locked(fn):
    with open(STATE + ".lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        fn()


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "daily":
        _locked(run_daily)
    elif cmd == "watch":
        _locked(run_watch)
    else:
        print(json.dumps(summary(), ensure_ascii=False, indent=1)[:3000])
