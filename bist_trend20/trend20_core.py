#!/usr/bin/env python3
"""BIST Trend-20: BIST'in en likit 60 hissesinde trend takibi (yalnız AL / nakit).

Kurallar (günlük kapanışla karar, ertesi gün açılışta işlem):
  Evren   : son 60 günün medyan TL hacmine göre en likit 60 hisse (en az 250 gün geçmiş).
  Giriş   : Kapanış > SMA100  VE  SMA50 > SMA200  VE  XU100 > XU100'ün SMA100'ü.
  Çıkış   : Kapanış < SMA100.
  Portföy : En fazla 20 pozisyon, her biri sermayenin 1/20'si. Boş slot sayısından çok
            aday varsa 6 aylık getirisi en yüksek olanlar seçilir.
  Nakit   : Boştaki para para piyasası fonunda (PPF) tutulur.
  Maliyet : Backtest tek yön %0,2 (komisyon %0,1 + kayma %0,1) varsayar.

Kullanım:
  python3 bist_trend.py --data DATA_DIR            # kayıtlı Yahoo json'larından
  python3 bist_trend.py --fetch DATA_DIR           # Yahoo'dan indir + hesapla
Çıktı: bugünkü sinyaller (AL / SAT / TUT) ve backtest özeti.
Bağımlılık: pandas, numpy.
"""
import argparse, glob, json, os, time, urllib.request
import numpy as np, pandas as pd

SYMS = """AEFES AGHOL AKBNK AKSA AKSEN ALARK ALFAS ALTNY ANSGR ARCLK ASELS ASTOR BALSU BERA BIMAS
BRSAN BRYAT BSOKE BTCIM CANTE CCOLA CIMSA CLEBI CWENE DOAS DOHOL DSTKF ECILC EGEEN EKGYO ENERY
ENJSA ENKAI EREGL EUPWR FENER FROTO GARAN GESAN GLRMK GRSEL GRTHO GSRAY GUBRF HALKB HEKTS ISCTR
ISMEN IZENR KCAER KCHOL KONTR KRDMD KTLEV LMKDC MAGEN MAVI MGROS MIATK MPARK OBAMS ODAS OTKAR
OYAKC PASEU PATEK PETKM PGSUS QUAGR RALYH REEDR SAHOL SASA SELEC SISE SKBNK SMRTG SOKM TABGD
TAVHL TCELL THYAO TKFEN TOASO TRALT TRENJ TRMET TSKB TSPOR TTKOM TTRAK TUKAS TUPRS TURSG ULKER
VAKBN VESTL YEOTK YKBNK ZOREN AGROT AHGAZ CVKMD GENIL KUYAS""".split()
TOP_LIQ, K, SMA_N, MOM_N = 60, 20, 100, 126
COST = 0.002

def fetch(d):
    os.makedirs(d, exist_ok=True)
    for t in [s + ".IS" for s in SYMS] + ["XU100.IS"]:
        u = f"https://query1.finance.yahoo.com/v8/finance/chart/{t}?period1=1577836800&period2={int(time.time())+86400}&interval=1d&events=div,splits"
        try:
            r = urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"})
            open(f"{d}/{t}.json", "w").write(urllib.request.urlopen(r, timeout=30).read().decode())
        except Exception as e:
            print("atlandı", t, e)
        time.sleep(0.3)

def load(d):
    C, O, V = {}, {}, {}
    for f in glob.glob(d + "/*.json"):
        t = os.path.basename(f)[:-5]
        j = json.load(open(f))["chart"]["result"][0]
        if "timestamp" not in j: continue
        q = j["indicators"]["quote"][0]
        adj = j["indicators"].get("adjclose", [{}])[0].get("adjclose", q["close"])
        df = pd.DataFrame({"o": q["open"], "c": q["close"], "v": q["volume"], "a": adj},
                          index=pd.to_datetime(j["timestamp"], unit="s").normalize())
        df = df[~df.index.duplicated(keep="last")].dropna(subset=["c"])
        f_ = df.a / df.c
        C[t], O[t], V[t] = df.a, df.o * f_, df.v * df.c
    C, O, V = (pd.DataFrame(x).sort_index() for x in (C, O, V))
    xu = C.pop("XU100.IS"); O.pop("XU100.IS"); V.pop("XU100.IS")
    C = C[C.notna().mean(1) > 0.5]
    O, V, xu = O.reindex(C.index), V.reindex(C.index), xu.reindex(C.index).ffill()
    alive = C.notna()
    O = O.where(O > 0).fillna(C)
    return C.ffill(), O.ffill(), V, xu, alive

def signals(C, V, xu, alive):
    liq = V.rolling(60, min_periods=40).median().rank(axis=1, ascending=False) <= TOP_LIQ
    liq &= alive & C.shift(250).notna()
    sma = C.rolling(SMA_N).mean()
    ent = (C > sma) & (C.rolling(50).mean() > C.rolling(200).mean())
    ent = ent.mul(xu > xu.rolling(SMA_N).mean(), axis=0) & liq
    prio = (C / C.shift(MOM_N) - 1).values
    Cv, Sv, Ev = C.values, sma.values, ent.fillna(False).values
    n, m = Cv.shape
    W = np.zeros((n, m)); inpos = np.zeros(m, bool)
    for t in range(n):
        inpos &= ~(Cv[t] < Sv[t])
        free = K - inpos.sum()
        if free > 0:
            cand = sorted(np.where(Ev[t] & ~inpos)[0], key=lambda j: -np.nan_to_num(prio[t, j]))
            inpos[cand[:free]] = True
        W[t, inpos] = 1.0 / K
    return pd.DataFrame(W, index=C.index, columns=C.columns)

def backtest(W, O):
    R = (O / O.shift(1) - 1)
    R = R.where(R.abs() < 0.25, 0).fillna(0)     # bölünme / veri hatası koruması
    gross = (W.shift(2).fillna(0) * R).sum(1)
    turn = (W.shift(1).fillna(0) - W.shift(2).fillna(0)).abs().sum(1)
    return gross - turn * COST, W.shift(2).fillna(0).sum(1)

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("--data"); ap.add_argument("--fetch")
    a = ap.parse_args(); d = a.fetch or a.data
    if a.fetch: fetch(d)
    C, O, V, xu, alive = load(d)
    W = signals(C, V, xu, alive)
    r, exp = backtest(W, O)
    now, prev = W.iloc[-1] > 0, W.iloc[-2] > 0
    print("Tarih:", C.index[-1].date(), "| XU100 trend:", "AÇIK" if xu.iloc[-1] > xu.rolling(SMA_N).mean().iloc[-1] else "KAPALI (yeni giriş yok)")
    print("AL  (yarın açılışta):", [c[:-3] for c in C.columns[now & ~prev]])
    print("SAT (yarın açılışta):", [c[:-3] for c in C.columns[~now & prev]])
    print("TUT:", [c[:-3] for c in C.columns[now & prev]], f"| doluluk {now.sum()}/{K}")
    for y in sorted(set(r.index.year)):
        ry = r[str(y)]; print(y, f"strateji {((1 + ry).prod() - 1) * 100:6.1f}%  XU100 {(xu[str(y)].iloc[-1] / xu[str(y)].iloc[0] - 1) * 100:6.1f}%  (nakit faizi hariç)")
