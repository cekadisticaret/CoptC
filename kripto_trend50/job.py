#!/usr/bin/env python3
"""Kripto Ajan · Kaldıraç Trend-50 Çoklu kağıt hesap işi (BTC ETH BNB XRP XLM DOGE; 2026-12-20 yeniden başladı).

  python3 job.py daily    # her gün 00:05 UTC (03:05 TSİ): günlük kapanıştan defteri yeniden hesapla
  python3 job.py watch    # saatte bir: canlı fiyatla açık kâr/zarar + stop uyarısı
  python3 job.py status   # özet (API ile aynı)

Kurallar kaldirac_core.py'de (kaldirac_trend.py'nin birebir kopyası). Kağıt hesap yalnız
başlangıç gününden sonra açılan işlemleri sayar; o gün açık olan eski pozisyonlara girilmez.
Dosya: state.json
"""
from __future__ import annotations

import fcntl, json, os, sys, time, urllib.request
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
STATE = os.path.join(HERE, "state.json")
START = os.getenv("KRIPTO_AJAN_START") or "2026-12-20"
ALGO = "Kaldıraç Trend-50 Çoklu"
KASA, DUR, MARGIN, LEV, MAX_POS = 6000.0, 4500.0, 200.0, 10, 5
NOT = MARGIN * LEV
FEE = 0.0005
FUND_L, FUND_S = 0.11 / 365, -0.03 / 365
COINS = ("BTC", "ETH", "BNB", "XRP", "XLM", "DOGE")   # sabit liste, SOL yok


def _now() -> str:
    return datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")


def load() -> dict:
    try:
        with open(STATE, encoding="utf-8") as f:
            st = json.load(f)
        if st.get("algo") == ALGO:
            return st
    except Exception:
        pass
    return {"algo": ALGO, "baslangic": START, "defter": [], "kasa": KASA, "zirve": KASA, "bildirilen": []}


def save(st: dict) -> None:
    tmp = STATE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False, indent=1)
    os.replace(tmp, STATE)


def _notify(title: str, body: str) -> None:
    try:
        sys.path.insert(0, os.path.join(os.path.dirname(HERE), "push"))
        import apns
        apns.safe_send(title, body, kind="agent", data={"tab": "crypto-agent", "side": "lev"})
    except Exception as e:  # noqa: BLE001
        print("bildirim gönderilemedi", e, flush=True)


def _fmt(x) -> str:
    return f"{float(x):,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")


def _mark(t: dict, px: float) -> float:
    """Açık işlemin canlı kâr/zararı (komisyon iki yön + fonlama dahil, teminatla sınırlı)."""
    d = 1 if t["yon"] == "LONG" else -1
    days = max((time.time() - datetime.fromisoformat(t["giris"].replace("Z", "+00:00")).timestamp()) / 86400, 0)
    ret = d * (px / float(t["giris_fiyat"]) - 1)
    pnl = NOT * (ret - 2 * FEE - (FUND_L if d > 0 else FUND_S) * days)
    return round(max(pnl, -MARGIN), 2)


def live_prices() -> dict:
    out = {}
    for c in COINS:
        try:
            u = f"https://fapi.binance.com/fapi/v1/premiumIndex?symbol={c}USDT"
            j = json.loads(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=15).read())
            out[c] = float(j["markPrice"])
        except Exception as e:  # noqa: BLE001
            print("fiyat alınamadı", c, e, flush=True)
    return out


def _median_qv(coin: str) -> float:
    """60 günlük medyan USDT hacmi (aynı gün aday fazlaysa öncelik için)."""
    try:
        u = f"https://fapi.binance.com/fapi/v1/klines?symbol={coin}USDT&interval=1d&limit=61"
        k = json.loads(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=20).read())
        v = sorted(float(r[7]) for r in k[:-1])
        return v[len(v) // 2] if v else 0.0
    except Exception:  # noqa: BLE001
        return 0.0


def _portfolio(rows: list, vol: dict) -> list:
    """Coin başı işlemleri zaman sırasıyla birleştirir: aynı anda en fazla MAX_POS pozisyon,
    özkaynak (kapanan işlemlerle) zirveden DUR düşerse yeni işlem yok."""
    rows = sorted(rows, key=lambda t: (t["giris"], -vol.get(t["coin"], 0)))
    kept, kasa, zirve, dur = [], KASA, KASA, False
    for t in rows:
        # bu girişten önce kapanmış işlemleri kasaya yaz
        for k in kept:
            if not k["acik"] and not k.get("_say") and k["cikis"] <= t["giris"]:
                k["_say"] = True; kasa += k["pnl"]; zirve = max(zirve, kasa)
                dur = dur or kasa < zirve - DUR
        acik_n = sum(1 for k in kept if k["acik"] or k["cikis"] > t["giris"])
        if dur or acik_n >= MAX_POS:
            continue
        kept.append(t)
    for k in kept:
        k.pop("_say", None)
    return kept


def run_daily(dry: bool = False) -> None:
    import pandas as pd
    import kaldirac_core as core
    st = load()
    bas = pd.Timestamp(st.get("baslangic") or START)
    eski = {(t["coin"], t["giris"], t["yon"]): t for t in st.get("defter") or []}
    rows, coins = [], {}
    for coin in COINS:
        df = core.fetch(coin, "binance")
        T = core.trades(df)
        sma = float(df.c.rolling(core.SMA_N).mean().iloc[-1])
        coins[coin] = {"kapanis": round(float(df.c.iloc[-1]), 8), "sma50": round(sma, 8),
                       "trend": "YUKARI" if df.c.iloc[-1] > sma else "ASAGI", "bar": str(df.index[-1].date())}
        if len(T):
            T.insert(0, "coin", coin)
            rows.append(T[T.giris >= bas])
    defter = []
    if rows:
        Y = pd.concat(rows).sort_values("giris")
        defter = json.loads(Y.to_json(orient="records", date_format="iso"))
        defter = _portfolio(defter, {c: _median_qv(c) for c in COINS})
    kapali = sum(t["pnl"] for t in defter if not t["acik"])
    st.update(defter=defter, kasa=round(KASA + kapali, 2), coins=coins, gunluk_at=_now())
    if dry:   # kuru çalıştırma: bildirim yok, state.json'a yazılmaz
        _mark_all(st)
        print(json.dumps({"defter": defter, "kasa": st["kasa"], "durum": durum(st)}, ensure_ascii=False, indent=1))
        return

    # bildirimler: yeni açılan / kapanan işlemler
    sent = set(st.get("bildirilen") or [])
    for t in defter:
        key_open = f"open:{t['coin']}:{t['giris']}:{t['yon']}"
        if key_open not in sent:
            sent.add(key_open)
            _notify(f"Kripto Ajan: {t['coin']} {t['yon']} açıldı",
                    f"Giriş {_fmt0(t['giris_fiyat'])} · stop {_fmt0(t['stop'])} · 200 USDT × 10x")
        if not t["acik"]:
            key_close = f"close:{t['coin']}:{t['giris']}:{t['yon']}"
            if key_close not in sent:
                sent.add(key_close)
                neden = {"stop": "stop oldu", "ters kesişim": "ters kesişimle kapandı",
                         "likidasyon": "likidasyon"}.get(t["neden"], t["neden"])
                _notify(f"Kripto Ajan: {t['coin']} {t['yon']} {neden}",
                        f"Çıkış {_fmt0(t['cikis_fiyat'])} · {t['pnl']:+.2f} USDT")
    st["bildirilen"] = sorted(sent)
    _mark_all(st)
    save(st)
    acik = [f"{t['coin']} {t['yon']}" for t in defter if t["acik"]]
    print(f"{_now()} defter {len(defter)} kasa {st['kasa']} açık {acik} {coins}", flush=True)


def _mark_all(st: dict, prices: dict | None = None) -> None:
    prices = prices if prices is not None else live_prices()
    acik_kar = 0.0
    for t in st.get("defter") or []:
        if t["acik"] and t["coin"] in prices:
            t["son_fiyat"] = round(prices[t["coin"]], 8)
            t["canli_pnl"] = _mark(t, prices[t["coin"]])
            acik_kar += t["canli_pnl"]
        elif t["acik"]:
            acik_kar += float(t.get("canli_pnl", t["pnl"]))
    st["acik_kar"] = round(acik_kar, 2)
    eq = st.get("kasa", KASA) + acik_kar
    st["zirve"] = round(max(float(st.get("zirve", KASA)), eq), 2)
    durdur = eq < st["zirve"] - DUR
    if durdur and not st.get("durdur"):
        _notify("Kripto Ajan: zarar sınırı aşıldı", f"Kasa zirveden {DUR:,.0f} USDT düştü, yeni işlem açılmayacak".replace(",", "."))
    st["durdur"] = bool(durdur)
    st["fiyatlar"] = {k: round(v, 8) for k, v in prices.items()}
    st["fiyat_at"] = _now()


def run_watch() -> None:
    st = load()
    prices = live_prices()
    sent = set(st.get("bildirilen") or [])
    for t in st.get("defter") or []:
        px = prices.get(t["coin"])
        if not t["acik"] or px is None:
            continue
        hit = px <= float(t["stop"]) if t["yon"] == "LONG" else px >= float(t["stop"])
        key = f"stopwarn:{t['coin']}:{t['giris']}:{t['yon']}"
        if hit and key not in sent:
            sent.add(key)
            _notify(f"Kripto Ajan: {t['coin']} {t['yon']} stop seviyesinde",
                    f"Fiyat {_fmt0(px)} · stop {_fmt0(t['stop'])} · işlem 03:00 kapanışında defterden düşülür")
    st["bildirilen"] = sorted(sent)
    _mark_all(st, prices)
    save(st)


# ---- Durum kartı ("neden bekliyor / hangi fiyatta sinyal gelir") ----
# Metinler kurala bağlı tek yerde; kural/evren değişirse yalnız bu fonksiyon değişir.
def _p(x, sign=False) -> str:
    return (f"{float(x):+.1f}" if sign else f"{float(x):.1f}").replace(".", ",")


def _fmt0(x) -> str:
    x = float(x)
    if x < 1:
        return f"{x:.4f}".replace(".", ",")
    return _fmt(x) if x < 100 else f"{x:,.0f}".replace(",", ".")


def durum(st: dict) -> dict:
    coins = st.get("coins") or {}
    prices = st.get("fiyatlar") or {}
    acik = {t["coin"]: t for t in (st.get("defter") or []) if t.get("acik")}
    satirlar = []
    for c in COINS:
        k = coins.get(c) or {}
        if not k.get("sma50"):
            continue
        kap, sma = float(k["kapanis"]), float(k["sma50"])
        uz = (kap / sma - 1) * 100
        row = {"coin": c, "kapanis": kap, "sma50": sma, "uzaklik_pct": round(uz, 2),
               "canli": prices.get(c), "bar": k.get("bar")}
        t = acik.get(c)
        if t:
            ters = "SHORT" if t["yon"] == "LONG" else "LONG"
            yon_txt = "altında" if t["yon"] == "LONG" else "üstünde"
            row.update(durum="AÇIK " + t["yon"], stop=t.get("stop"),
                       metin=f"{t['yon']} açık · stop {_fmt0(t['stop'])} · günlük kapanış SMA50 (~{_fmt0(sma)}) "
                             f"{yon_txt} olursa kapanır ve {ters} açılır")
        elif kap > sma:
            row.update(durum="BEKLİYOR", metin=f"Fiyat SMA50'nin %{_p(uz)} üstünde, kesişim olmadan giriş yok · "
                                               f"günlük kapanış ~{_fmt0(sma)} altına inerse SHORT sinyali")
        else:
            row.update(durum="BEKLİYOR", metin=f"Fiyat SMA50'nin %{_p(abs(uz))} altında · "
                                               f"günlük kapanış ~{_fmt0(sma)} üstünde olursa LONG sinyali")
        satirlar.append(row)
    if st.get("durdur"):
        ozet = "Zarar sınırı aşıldı: yeni işlem açılmıyor"
    elif acik:
        ozet = f"{len(acik)} açık pozisyon"
    else:
        ozet = "Pozisyon yok · yeni SMA50 kesişimi bekleniyor"
    return {"ozet": ozet, "kontrol": "Her gün 03:00 TSİ kapanışı (SMA50 her gün biraz kayar, seviyeler yaklaşıktır)",
            "satirlar": satirlar}


def summary() -> dict:
    st = load()
    defter = st.get("defter") or []
    acik = [t for t in defter if t.get("acik")]
    kapali = [t for t in defter if not t.get("acik")]
    kasa = float(st.get("kasa", KASA))
    acik_kar = float(st.get("acik_kar", 0))
    win = [t for t in kapali if t["pnl"] > 0]
    return {
        "ok": True, "algo": ALGO, "coin_list": list(COINS), "max_poz": MAX_POS, "teminat_max": MARGIN * MAX_POS, "baslangic": st.get("baslangic", START),
        "baslangic_kasa": KASA, "kasa": round(kasa, 2), "acik_kar": round(acik_kar, 2),
        "ozkaynak": round(kasa + acik_kar, 2), "pnl": round(kasa + acik_kar - KASA, 2),
        "pnl_pct": round((kasa + acik_kar - KASA) / KASA * 100, 2),
        "zirve": st.get("zirve", KASA), "durdur": bool(st.get("durdur")),
        "teminat": MARGIN, "kaldirac": LEV, "kullanilan_teminat": MARGIN * len(acik),
        "acik": acik, "kapanan": list(reversed(kapali))[:60], "kapanan_n": len(kapali),
        "isabet": round(len(win) / len(kapali) * 100, 1) if kapali else None,
        "coins": st.get("coins") or {}, "fiyatlar": st.get("fiyatlar") or {},
        "gunluk_at": st.get("gunluk_at"), "fiyat_at": st.get("fiyat_at"),
        "durum": durum(st),
        "kurallar": "BTC, ETH, BNB, XRP, XLM, DOGE · günlük kapanış (03:00) SMA50'yi yukarı keserse LONG, aşağı keserse SHORT · "
                    "200 USDT × 10x · stop %5 · kâr al yok, ters kesişimde çevir · en fazla 5 pozisyon · "
                    "kasa 6.000 USDT, zirveden 4.500 düşüşte yeni işlem yok",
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
        run_daily(dry=True)
    else:
        print(json.dumps(summary(), ensure_ascii=False, indent=1)[:3000])
