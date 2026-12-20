#!/usr/bin/env python3
"""Kripto Ajan · Kaldıraçsız (Kırılım-20) kağıt portföy işi, 100.000 USDT, yalnız LONG. BTC/ETH/SOL hariç.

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
DURUM = os.path.join(HERE, "durum.json")  # yalnız bilgi kartı; kağıt defteri etkilemez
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
    try:
        _save_durum(build_durum(core, C, V, W, A, btc_ok, st.get("poz") or {}))
    except Exception as e:  # noqa: BLE001
        print("durum yazılamadı", e, flush=True)
    print(f"{_now()} değer {st['deger']} nakit {round(st['nakit'], 2)} poz {list(st['poz'])} BTC izni {st['btc_izin']}", flush=True)


# ---- Durum kartı ("neden bekliyor / hangi fiyatta sinyal gelir") ----
# Kurala bağlı metinler tek yerde; evren/kural değişirse yalnız burası değişir.
def _p(x, sign=False) -> str:
    return (f"{float(x):+.1f}" if sign else f"{float(x):.1f}").replace(".", ",")


def _fmt0(x) -> str:
    x = float(x)
    return _fmt(x, 4 if x < 1 else 2) if x < 100 else f"{x:,.0f}".replace(",", ".")


def build_durum(core, C, V, W, A, btc_ok, poz: dict) -> dict:
    import numpy as np
    d = C.index[-1]
    cek = []
    for c in core.CORE:
        kap = float(C[c].iloc[-1]); sma = float(C[c].rolling(core.CORE_SMA).mean().iloc[-1])
        uz = (kap / sma - 1) * 100
        tut = c in poz
        metin = (f"Tutuluyor · günlük kapanış SMA50 (~{_fmt0(sma)}) altına inerse satılır" if tut else
                 f"Nakitte · SMA50'nin %{_p(abs(uz))} altında, kapanış ~{_fmt0(sma)} üstüne çıkarsa alınır"
                 if kap <= sma else f"Kapanış SMA50 (~{_fmt0(sma)}) üstünde, sıradaki kapanışta alınır")
        cek.append({"coin": c, "kapanis": round(kap, 6), "sma50": round(sma, 6), "uzaklik_pct": round(uz, 2),
                    "durum": "TUT" if tut else "NAKİT", "metin": metin})
    btc = float(C["BTC"].iloc[-1]); s100 = float(C["BTC"].rolling(core.BTC_SMA).mean().iloc[-1])
    izin = bool(btc_ok.iloc[-1])
    # bugünkü işlem evreni (core.weights ile aynı likidite kuralı)
    alive = C.notna()
    turn = V.where(alive).rolling(60, min_periods=30).median()
    turn = turn.drop(columns=[c for c in getattr(core, "EXCL", ()) if c in turn.columns])
    liq = (turn.rank(axis=1, ascending=False) <= core.TOP) & alive[turn.columns] & (alive[turn.columns].rolling(core.HIST).sum() >= core.HIST)
    evren = [c for c in turn.iloc[-1].sort_values(ascending=False).index if bool(liq.iloc[-1].get(c, False))]
    hi = C.ffill().rolling(core.ENTRY_N).max().shift(1).iloc[-1]
    aday = []
    for c in evren:
        if c in poz or not np.isfinite(hi.get(c, np.nan)):
            continue
        kap = float(C[c].iloc[-1]); h = float(hi[c])
        aday.append({"coin": c, "kapanis": round(kap, 8), "zirve50": round(h, 8), "uzaklik_pct": round((h / kap - 1) * 100, 2)})
    aday.sort(key=lambda x: x["uzaklik_pct"])
    k_metin = (f"Kırılım izni açık (BTC SMA100 ~{_fmt0(s100)} üstünde) · 50 günlük zirvesini kıran coin alınır"
               if izin else
               f"Kırılım girişleri kapalı · BTC {_fmt0(btc)}, SMA100 ~{_fmt0(s100)} (%{_p((s100 / btc - 1) * 100)} yukarıda); "
               f"BTC günlük kapanışı SMA100 üstüne çıkınca girişler açılır")
    acik_n = sum(1 for c in poz if c not in core.CORE)
    # Uygulamanın gösterdiği genel satırlar (kural değişirse yalnız metinler değişir)
    satirlar = [dict(r) for r in cek]
    satirlar.append({"coin": "Kırılım", "durum": "AÇIK" if izin else "KAPALI", "metin": k_metin,
                     "uzaklik_pct": None if izin else round((btc / s100 - 1) * 100, 2)})
    if aday:
        satirlar.append({"coin": "Adaylar", "durum": f"{acik_n}/{core.K} slot",
                         "metin": "50 günlük zirveye en yakın: " + ", ".join(
                             f"{x['coin']} %{_p(x['uzaklik_pct'])}" for x in aday[:3]), "uzaklik_pct": None})
    return {
        "satirlar": satirlar,
        "bar": str(d.date()), "at": _now(),
        "ozet": ("Hepsi nakitte · " if not poz else f"{len(poz)} pozisyon · ") +
                ("kırılım izni açık" if izin else "BTC SMA100 altında, kırılım kapalı"),
        "kontrol": "Her gün 03:00 TSİ kapanışı (ortalamalar her gün kayar, seviyeler yaklaşıktır)",
        "cekirdek": cek,
        "kirilim": {"izin": izin, "btc": round(btc, 2), "btc_sma100": round(s100, 2),
                    "uzaklik_pct": round((s100 / btc - 1) * 100, 2), "metin": k_metin,
                    "slot": f"{acik_n}/{core.K}", "evren": evren, "adaylar": aday[:3]},
    }


def _save_durum(du: dict) -> None:
    tmp = DURUM + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(du, f, ensure_ascii=False, indent=1)
    os.replace(tmp, DURUM)


def run_plan(fetch: bool = True) -> None:
    """Kuru çalıştırma: veriyi indirir, durum kartını yazar; kağıt defter (kagit.json) değişmez."""
    import spot_core as core
    if fetch:
        core.fetch_binance(DATA)
    C, V = core.load(DATA)
    W, A, R, btc_ok = core.weights(C, V)
    du = build_durum(core, C, V, W, A, btc_ok, load().get("poz") or {})
    _save_durum(du)
    print(json.dumps(du, ensure_ascii=False, indent=1))


def run_watch() -> None:
    st = load()
    _mark(st, live_prices())
    save(st)


def _load_durum():
    try:
        with open(DURUM, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return None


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
        "ok": True, "algo": "Kırılım-20 (kaldıraçsız)", "baslangic_kasa": SERMAYE,
        "deger": round(deger, 2), "nakit": round(float(st.get("nakit", SERMAYE)), 2),
        "yatirim": round(yatirim, 2), "doluluk_pct": round(yatirim / deger * 100, 1) if deger else 0,
        "pnl": round(deger - SERMAYE, 2), "pnl_pct": round((deger - SERMAYE) / SERMAYE * 100, 2),
        "poz": poz, "defter": list(reversed(defter))[:80], "satis_n": len(satis),
        "isabet": round(len(win) / len(satis) * 100, 1) if satis else None,
        "cekirdek": {}, "btc_izin": st.get("btc_izin"),
        "btc_sma100": st.get("btc_sma100"), "son_bar": st.get("son"),
        "gunluk_at": st.get("gunluk_at"), "fiyat_at": st.get("fiyat_at"),
        "durum": _load_durum(),
        "kurallar": "BTC/ETH/SOL ve stabil coinler hariç en likit 20 coin (60 günlük medyan hacim, ≥200 gün geçmiş) · "
                    "giriş: kapanış 50 günlük zirveyi kırarsa ve BTC kapanışı SMA100 üstündeyse · 10 slot × %10 "
                    "(oynaklık %80 üstündeyse küçülür) · çıkış: kapanış 10 günlük dibin altına inerse · kaldıraçsız, yalnız alım",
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
    elif cmd == "plan":
        run_plan(fetch="--offline" not in sys.argv)
    else:
        print(json.dumps(summary(), ensure_ascii=False, indent=1)[:3000])
