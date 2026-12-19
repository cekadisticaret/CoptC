#!/usr/bin/env python3
"""Kaldıraç Trend-50: BTC ve ETH'de 10x kaldıraçlı, long/short kağıt sistem.

Kurallar (günlük mum kapanışı 00:00 UTC = 03:00 TSİ, işlem hemen ardından piyasa emriyle):
  Coinler : BTCUSDT ve ETHUSDT perpetual (Binance USDT-M). Her coinde aynı anda en fazla 1 pozisyon.
  Boyut   : her işlem 200 USDT teminat × 10x = 2.000 USDT pozisyon, izole marj.
  LONG    : kapanış SMA50'yi aşağıdan yukarı keserse.   SHORT : yukarıdan aşağı keserse.
  Stop    : giriş fiyatından %5 ters (= teminatın ~%50'si, ~-104 USDT masrafla). Likidasyon ~%9,5'te, stop ondan önce.
  Çıkış   : ters kesişimde kapat ve ters yönde aç. Stop olduysa bir sonraki kesişime kadar bekle.
  Kasa    : 3.000 USDT. Aynı anda en fazla 400 USDT teminat kullanılır.
  Sınırlar: günlük: bir günde en fazla 2 stop (~-210 USDT), yapısal sınır.
            toplam: kasa zirvesinden 2.000 USDT düşerse sistemi durdur ve yeniden değerlendir
            (2019-2026 backtest'in en kötü düşüşü ~-1.560 USDT, 14 ardışık kayıp).
Maliyet varsayımı: tek yön taker %0,05 + kayma %0,03; long fonlama yıllık %11 öder, short yıllık %3 alır.

Kullanım:
  python3 kaldirac_trend.py                       # Yahoo'dan veri, sinyal + backtest
  python3 kaldirac_trend.py --source binance      # Binance fapi'den (sunucu)
  python3 kaldirac_trend.py --state kaldirac.json # kağıt hesabı ve işlem defterini JSON'da tut
Bağımlılık: pandas, numpy.
"""
import argparse, json, os, time, urllib.request
import numpy as np, pandas as pd

COINS = ("BTC", "ETH"); SMA_N = 50; STOP = 0.05
MARGIN, LEV = 200.0, 10; NOT = MARGIN * LEV; LIQ = 0.095
FEE, SLIP = 0.0005, 0.0003
FUND_L, FUND_S = 0.11 / 365, -0.03 / 365       # günlük, notional üstünden (short için eksi = alır)
KASA, DUR = 3000.0, 2000.0

def _get(u):
    return json.loads(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"}), timeout=30).read())

def fetch(coin, source):
    if source == "binance":
        rows, end = [], None
        for _ in range(4):
            k = _get(f"https://fapi.binance.com/fapi/v1/klines?symbol={coin}USDT&interval=1d&limit=1000" + (f"&endTime={end}" if end else ""))
            if not k: break
            rows = k + rows; end = k[0][0] - 1
            if len(k) < 1000: break
        rows = [r for r in rows if r[6] < time.time() * 1000]           # kapanmamış mumu at
        df = pd.DataFrame([[float(x) for x in r[1:5]] for r in rows], columns=list("ohlc"),
                          index=pd.to_datetime([r[0] for r in rows], unit="ms"))
    else:
        j = _get(f"https://query1.finance.yahoo.com/v8/finance/chart/{coin}-USD?period1=1514764800&period2={int(time.time())+86400}&interval=1d")["chart"]["result"][0]
        q = j["indicators"]["quote"][0]
        df = pd.DataFrame({"o": q["open"], "h": q["high"], "l": q["low"], "c": q["close"]},
                          index=pd.to_datetime(j["timestamp"], unit="s").normalize()).dropna()
        df = df[df.index < pd.Timestamp.now("UTC").tz_localize(None).normalize()]
    df = df[~df.index.duplicated(keep="last")]
    df["o"] = df.c.shift(1)            # kripto 7/24: açılış = önceki kapanış (backtest ile aynı)
    df["h"] = df[["h", "o", "c"]].max(axis=1); df["l"] = df[["l", "o", "c"]].min(axis=1)
    return df.dropna()

def trades(df):
    """Kuralların birebir simülasyonu. Son satırda açık pozisyon varsa 'acik' True döner."""
    up = (df.c > df.c.rolling(SMA_N).mean()).values
    o, h, l, c = df.o.values, df.h.values, df.l.values, df.c.values; n = len(c)
    cross = np.zeros(n, int); cross[SMA_N:] = np.where(up[SMA_N:] & ~up[SMA_N-1:-1], 1, np.where(~up[SMA_N:] & up[SMA_N-1:-1], -1, 0))
    T, i = [], 0
    while i < n - 1:
        d = cross[i]
        if d == 0: i += 1; continue
        e = o[i+1] * (1 + d * SLIP); sp = e * (1 - d * STOP); k = i + 1; why = "ters kesişim"; acik = False; nxt = None
        while True:
            if (d > 0 and l[k] <= sp) or (d < 0 and h[k] >= sp):
                xp = (min(o[k], sp) * (1 - SLIP)) if d > 0 else (max(o[k], sp) * (1 + SLIP)); why = "stop"; break
            if (up[k] and d < 0) or (not up[k] and d > 0) or k == n - 1:
                nxt = k                      # ters kesişim barı: aynı kapanışta ters yönde yeni işlem
                if k + 1 < n: xp = o[k+1] * (1 - d * SLIP); k += 1
                else: xp = c[k]; acik = True; why = "açık"
                break
            k += 1
        ret = d * (xp / e - 1)
        if ret <= -LIQ: ret, why = -1 / LEV, "likidasyon"
        pnl = max(NOT * (ret - 2 * FEE - (FUND_L if d > 0 else FUND_S) * (k - i)), -MARGIN)
        T.append(dict(giris=df.index[i+1] if i + 1 < n else df.index[i], cikis=df.index[min(k, n-1)], yon="LONG" if d > 0 else "SHORT",
                      giris_fiyat=round(e, 2), cikis_fiyat=round(xp, 2), stop=round(e * (1 - d * STOP), 2), pnl=round(pnl, 2), neden=why, acik=acik))
        i = nxt if (nxt is not None and why != "açık") else k   # stop sonrası yeni kesişimi bekle
    return pd.DataFrame(T)

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--source", choices=["yahoo", "binance"], default="yahoo"); ap.add_argument("--state")
    a = ap.parse_args(); ALL = []
    for coin in COINS:
        df = fetch(coin, a.source); T = trades(df); T.insert(0, "coin", coin); ALL.append(T)
        s = df.c.rolling(SMA_N).mean().iloc[-1]; last = T.iloc[-1]
        print(f"{coin}: kapanış {df.c.iloc[-1]:,.2f}  SMA50 {s:,.2f}  ({df.index[-1].date()})")
        if last.acik:
            unreal = last.pnl
            print(f"   AÇIK {last.yon} {last.giris.date()}'den beri, giriş {last.giris_fiyat:,.2f}, stop {last.stop:,.2f}, kâr/zarar ≈ {unreal:+.0f} USDT")
        else:
            print(f"   Pozisyon yok (son işlem {last.yon} {last.neden} ile {last.cikis.date()}'de kapandı). Sonraki kesişimi bekle.")
    T = pd.concat(ALL).sort_values("giris").reset_index(drop=True); C = T[~T.acik]
    for lab, x in (("2019-2023", C[(C.giris >= "2019") & (C.giris < "2024")]), ("2024-2026", C[C.giris >= "2024"])):
        eq = x.sort_values("cikis").pnl.cumsum()
        print(f"{lab}: {len(x)} işlem, isabet %{(x.pnl > 0).mean()*100:.0f}, toplam {x.pnl.sum():+,.0f} USDT, en kötü düşüş {(eq - eq.cummax().clip(lower=0)).min():,.0f} USDT, likidasyon {(x.neden=='likidasyon').sum()}")
    Y = C[C.giris >= "2019"]; print("Yıllar (kapanan işlemler):", Y.groupby(Y.giris.dt.year).pnl.sum().round(0).astype(int).to_dict())
    if a.state:
        prev = json.load(open(a.state)) if os.path.exists(a.state) else {"baslangic": str(pd.Timestamp.now().date()), "defter": []}
        bas = pd.Timestamp(prev["baslangic"])
        yeni = T[T.giris >= bas]   # kağıt hesap yalnız başlangıç gününden sonra açılan işlemleri sayar
        kapali = yeni[~yeni.acik].pnl.sum(); acik = yeni[yeni.acik].pnl.sum()
        prev.update(defter=json.loads(yeni.to_json(orient="records", date_format="iso")),
                    kasa=round(KASA + kapali, 2), acik_kar=round(acik, 2), durdur=bool(KASA + kapali + acik < KASA - DUR))
        json.dump(prev, open(a.state, "w"), indent=1, ensure_ascii=False)
        print(f"Kağıt hesap ({a.state}): kasa {prev['kasa']:,.0f} USDT + açık {acik:+,.0f}" + ("  !! ZARAR SINIRI AŞILDI, DURDUR" if prev["durdur"] else ""))
