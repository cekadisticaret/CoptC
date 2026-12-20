#!/usr/bin/env python3
"""Kripto Trend: Binance USDT-M perpetual'da 100.000 USDT'lik kağıt portföy (yalnız LONG, kaldıraçsız).

İki bölüm, sermaye yarı yarıya:
  1) ÇEKİRDEK (%50): BTC ve ETH, her biri sermayenin %25'i.
       Tut  : günlük kapanış > kendi SMA50'si.     Sat : kapanış < SMA50.
  2) KIRILIM AVCISI (%50): en fazla 10 slot, slot başı sermayenin %5'i.
       Evren: son 60 günün medyan USD hacmine göre en likit 20 coin (stabil hariç, en az 200 gün geçmiş).
       Giriş: kapanış > önceki 50 günün en yüksek kapanışı  VE  BTC > BTC'nin SMA100'ü.
       Boyut: slot × min(1, %80 / coin'in 30 günlük yıllık oynaklığı)  (oynak coin'e daha az para).
       Çıkış: kapanış < önceki 10 günün en düşük kapanışı (ayrı stop yok, bu çıkış stoptur).
       Öncelik: boş slottan çok aday varsa 90 günlük getirisi en yüksek olanlar.
  Karar günlük mum kapanışında (00:00 UTC = 03:00 TSİ), işlem hemen ardından piyasa emriyle.
  Boştaki USDT bekler. Maliyet varsayımı: tek yön %0,1 (taker %0,05 + kayma %0,05), long fonlama yıllık ~%11.

Kullanım:
  python3 kripto_trend.py --source yahoo   --data veri/            # Yahoo'dan indir (bulut ortamı)
  python3 kripto_trend.py --source binance --data veri/            # Binance fapi'den indir (sunucu)
  python3 kripto_trend.py --source yahoo   --data veri/ --offline  # indirmeden, kayıtlı veriden
  --state kagit.json : kağıt portföyü bu dosyada tutar; her çalıştırmada bugünkü kapanıştan
                       AL/SAT uygular ve işlem defterine yazar (aynı gün iki kez çalışırsa tekrar etmez).
Bağımlılık: pandas, numpy.
"""
import argparse, glob, json, os, time, urllib.request
import numpy as np, pandas as pd

SERMAYE = 100_000.0
CORE = (); CORE_W = 0.0; CORE_SMA = 50   # 2026-12-20: çekirdek kaldırıldı, sermayenin tamamı kırılımda
TOP, K, SLOT_W, ENTRY_N, EXIT_N, BTC_SMA, VOL_TGT, MOM_N, HIST = 20, 10, 0.10, 50, 10, 100, 0.80, 90, 200
COST, FUND = 0.001, 0.11 / 365
STABLE = {"USDT", "USDC", "BUSD", "TUSD", "FDUSD", "DAI", "USDP", "USDE", "USD1", "PYUSD", "RLUSD", "EUR", "XUSD", "BFUSD",
          "USDS", "USDD", "GUSD", "LUSD", "FRAX", "SUSD", "EURI", "AEUR", "USDB", "USTC", "PAXG", "XAUT"}
EXCL = {"BTC", "ETH", "SOL"}   # işlem evreninden hariç (BTC yalnız filtre için yüklenir)

# Yahoo sembolleri (Binance perp'te işlem gören / görmüş coinler; LUNC, FTT gibi çökenler bilerek var)
YAHOO = """BTC ETH BNB SOL XRP ADA DOGE TRX AVAX DOT LINK POL28321 LTC BCH ATOM UNI7083 ETC XLM FIL NEAR
APT21794 ARB11841 OP SUI20947 SHIB PEPE24478 INJ AAVE ALGO VET ICP HBAR SAND MANA AXS EOS XTZ THETA
EGLD CRV MKR SNX COMP5692 GRT6719 RUNE KSM ZEC DASH XMR NEO WAVES CHZ ENJ APE18876 LDO IMX10603 STX4847
SEI WIF BONK FET RENDER LUNC LUNA20314 FTT 1INCH SUSHI YFI ZIL ONE3945 CELO KAVA BAT IOTA QTUM ONT ICX OMG
HNT FLOW AR ROSE MINA GMT18069 DYDX ENS BLUR JUP29210 ENA PYTH WLD STRK22691 TAO22974 ONDO HYPE32196
TRUMP35336 FLOKI ORDI JASMY KAS CFX MASK8536 SKL ANKR STORJ OCEAN AGIX GMX11857 CAKE BSV XEM SXP BAND
ZRX KNC REN LRC SRM UNFI NOT OM VIRTUAL S32684 ETHFI W BOME""".split()

def _get(u):
    r = urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"})
    return json.loads(urllib.request.urlopen(r, timeout=30).read())

def fetch_yahoo(d):
    os.makedirs(d, exist_ok=True)
    for s in YAHOO:
        u = f"https://query1.finance.yahoo.com/v8/finance/chart/{s}-USD?period1=1514764800&period2={int(time.time())+86400}&interval=1d"
        try:
            j = _get(u)["chart"]["result"][0]; q = j["indicators"]["quote"][0]
            name = s if s == "1INCH" else "".join(ch for ch in s if not ch.isdigit())
            pd.DataFrame({"t": j["timestamp"], "c": q["close"], "v": q["volume"]}).to_csv(f"{d}/{name}.csv", index=False)
        except Exception as e:
            print("atlandı", s, e)
        time.sleep(0.25)

def fetch_binance(d, n=80):
    """USDT-M perpetual: 24s hacmi en yüksek n kontrat, günlük mum (quote hacim = USDT)."""
    os.makedirs(d, exist_ok=True)
    info = _get("https://fapi.binance.com/fapi/v1/exchangeInfo")
    perp = {s["symbol"]: s["baseAsset"] for s in info["symbols"]
            if s["contractType"] == "PERPETUAL" and s["quoteAsset"] == "USDT" and s["status"] == "TRADING"}
    tick = sorted((t for t in _get("https://fapi.binance.com/fapi/v1/ticker/24hr") if t["symbol"] in perp),
                  key=lambda t: -float(t["quoteVolume"]))[:n]
    for t in tick:
        sym = t["symbol"]; rows = []; end = None
        for _ in range(4):  # 4 × 1000 gün yeter
            u = f"https://fapi.binance.com/fapi/v1/klines?symbol={sym}&interval=1d&limit=1000" + (f"&endTime={end}" if end else "")
            k = _get(u)
            if not k: break
            rows = k + rows; end = k[0][0] - 1
            if len(k) < 1000: break
        # son mum henüz kapanmadıysa at
        rows = [r for r in rows if r[6] < time.time() * 1000]
        name = perp[sym].replace("1000", "") if perp[sym].startswith("1000") else perp[sym]
        pd.DataFrame({"t": [r[0] // 1000 for r in rows], "c": [float(r[4]) for r in rows],
                      "v": [float(r[7]) for r in rows]}).to_csv(f"{d}/{name}.csv", index=False)
        time.sleep(0.2)

def load(d):
    C, V = {}, {}
    for f in glob.glob(d + "/*.csv"):
        n = os.path.basename(f)[:-4]
        if n in STABLE: continue
        x = pd.read_csv(f).dropna()
        x.index = pd.to_datetime(x.t, unit="s").dt.normalize()
        x = x[~x.index.duplicated(keep="last")]; x = x[x.c > 0]
        if len(x) < 30: continue
        C[n], V[n] = x.c, x.v
    C, V = pd.DataFrame(C).sort_index(), pd.DataFrame(V).sort_index()
    # bugünün (kapanmamış) mumunu at
    today = pd.Timestamp.now("UTC").tz_localize(None).normalize()
    C, V = C[C.index < today], V[V.index < today]
    return C, V

def weights(C, V):
    alive = C.notna(); C = C.ffill()
    R = C.pct_change(fill_method=None).where(alive & alive.shift(1)).fillna(0)
    idx, cols = C.index, list(C.columns)
    W = pd.DataFrame(0.0, index=idx, columns=cols)
    for c in CORE:
        if c in C: W[c] = CORE_W * (C[c] > C[c].rolling(CORE_SMA).mean())
    turn = V.where(alive).rolling(60, min_periods=30).median()
    turn = turn.drop(columns=[c for c in EXCL if c in turn.columns])
    liq = (turn.rank(axis=1, ascending=False) <= TOP) & alive[turn.columns] & (alive[turn.columns].rolling(HIST).sum() >= HIST)
    liq = liq.reindex(columns=C.columns, fill_value=False)
    btc_ok = C["BTC"] > C["BTC"].rolling(BTC_SMA).mean()
    hi = C.rolling(ENTRY_N).max().shift(1); lo = C.rolling(EXIT_N).min().shift(1)
    ent = ((C > hi) & liq).mul(btc_ok, axis=0).fillna(False).values.astype(bool)
    vol = R.where(alive).rolling(30).std() * np.sqrt(365)
    size = (VOL_TGT / vol).clip(upper=1.0).values
    pr = (C / C.shift(MOM_N) - 1).values
    Cv, Lv, Av = C.values, lo.values, alive.values
    n, m = Cv.shape; Wa = np.zeros((n, m)); inpos = np.zeros(m, bool); w = np.zeros(m)
    for t in range(n):
        out = inpos & ((Cv[t] < Lv[t]) | ~Av[t]); inpos &= ~out; w[out] = 0
        free = K - inpos.sum()
        if free > 0:
            cand = sorted(np.where(ent[t] & ~inpos)[0], key=lambda j: -np.nan_to_num(pr[t, j], nan=-9))[:free]
            for j in cand:
                inpos[j] = True; w[j] = SLOT_W * min(1.0, np.nan_to_num(size[t, j], nan=1.0))
        Wa[t] = w * inpos
    A = pd.DataFrame(Wa, index=idx, columns=cols)
    return W, A, R, btc_ok

def backtest(W, R):
    Wh = W.shift(1).fillna(0)
    turn = (Wh - Wh.shift(1).fillna(0)).abs().sum(axis=1)
    return (Wh * R).sum(axis=1) - turn * COST - Wh.sum(axis=1) * FUND

def stats(r):
    eq = (1 + r).cumprod(); y = len(r) / 365
    return eq.iloc[-1] - 1, eq.iloc[-1] ** (1 / y) - 1, (eq / eq.cummax() - 1).min(), r.mean() / r.std() * np.sqrt(365)

def paper(state_path, Wt, C):
    """Kağıt portföy: hedef ağırlıkları bugünkü kapanışla uygular, defter tutar."""
    d = C.index[-1].strftime("%Y-%m-%d"); px = C.ffill().iloc[-1]
    st = json.load(open(state_path)) if os.path.exists(state_path) else {"nakit": SERMAYE, "poz": {}, "defter": [], "son": None}
    if st["son"] == d: return st
    def deger(): return st["nakit"] + sum(p["adet"] * px[c] for c, p in st["poz"].items())
    toplam = deger()
    for c in list(st["poz"]):
        if Wt.get(c, 0) <= 0:
            p = st["poz"].pop(c); tutar = p["adet"] * px[c]
            st["nakit"] += tutar * (1 - COST)
            st["defter"].append({"tarih": d, "islem": "SAT", "coin": c, "fiyat": float(px[c]), "usdt": round(tutar, 2),
                                 "kar_%": round((px[c] / p["giris"] - 1) * 100, 2)})
    for c, w in Wt.items():
        if w > 0 and c not in st["poz"]:
            tutar = min(w * toplam, st["nakit"])
            if tutar < 10: continue
            st["nakit"] -= tutar
            st["poz"][c] = {"adet": tutar * (1 - COST) / px[c], "giris": float(px[c]), "tarih": d}
            st["defter"].append({"tarih": d, "islem": "AL", "coin": c, "fiyat": float(px[c]), "usdt": round(tutar, 2)})
    st["son"] = d; st["deger"] = round(deger(), 2)
    json.dump(st, open(state_path, "w"), indent=1, ensure_ascii=False)
    return st

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", choices=["yahoo", "binance"], default="yahoo")
    ap.add_argument("--data", default="veri"); ap.add_argument("--offline", action="store_true")
    ap.add_argument("--state"); a = ap.parse_args()
    if not a.offline: (fetch_yahoo if a.source == "yahoo" else fetch_binance)(a.data)
    C, V = load(a.data)
    W, A, R, btc_ok = weights(C, V)
    T = W + A
    r = backtest(T, R)
    d = C.index[-1]
    print(f"Son kapanış: {d.date()} | BTC {C['BTC'].iloc[-1]:,.0f} | BTC>SMA100 (kırılım izni): {'EVET' if btc_ok.iloc[-1] else 'HAYIR'}")
    for c in CORE:
        s = C[c].rolling(CORE_SMA).mean().iloc[-1]
        print(f"  Çekirdek {c}: kapanış {C[c].iloc[-1]:,.2f}  SMA50 {s:,.2f} -> {'TUT/AL' if W[c].iloc[-1] > 0 else 'NAKİT'}")
    now, prev = T.iloc[-1], T.iloc[-2]
    print("AL :", {c: f"{now[c]*SERMAYE:,.0f} USDT" for c in T.columns if now[c] > 0 and prev[c] == 0})
    print("SAT:", [c for c in T.columns if now[c] == 0 and prev[c] > 0])
    print("TUT:", {c: f"%{now[c]*100:.1f}" for c in T.columns if now[c] > 0 and prev[c] > 0}, f"| yatırımda %{now.sum()*100:.0f}, nakit %{(1-now.sum())*100:.0f}")
    for lab, a_, b_ in (("2019-23", "2019", "2023"), ("2024-26", "2024", "2026"), ("Son 1 yıl", str((d - pd.Timedelta(days=365)).date()), str(d.date()))):
        top, cagr, dd, sh = stats(r[a_:b_])
        print(f"  {lab:9s} getiri {top*100:7.0f}%  yıllık {cagr*100:5.0f}%  maxDD {dd*100:4.0f}%  Sharpe {sh:.2f}")
    print("  Yıllar:", " ".join(f"{y}:{((1 + r[str(y)]).prod() - 1) * 100:+.0f}%" for y in sorted(set(r.index.year)) if y >= 2019))
    if a.state:
        st = paper(a.state, T.iloc[-1].to_dict(), C)
        print(f"Kağıt portföy ({a.state}): değer {st['deger']:,.0f} USDT, nakit {st['nakit']:,.0f}, pozisyon {list(st['poz'])}")
