#!/usr/bin/env python3
"""BIST Trend-20 sinyal + kağıt portföy işi.

  python3 job.py signal   # hafta içi 18:40 — kapanıştan AL/SAT/TUT, ertesi açılış emirleri
  python3 job.py fill     # hafta içi 10:15 — bekleyen emirleri açılış fiyatından kağıtta doldur
  python3 job.py status   # özet

Dosyalar (bu klasörde):
  data/prices/*.json   Yahoo günlük veri önbelleği
  signals.json         son sinyal çıktısı
  paper.json           kağıt portföy (nakit, pozisyonlar, bekleyen emirler, işlemler)
"""
from __future__ import annotations

import fcntl, json, math, os, sys, time, urllib.request
from datetime import datetime
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)


class _LazyCore:
    """pandas'ı yalnız sinyal/doldurma işinde yükle; API özeti (summary) pandas'sız kalsın."""

    def __getattr__(self, name):
        import trend20_core
        return getattr(trend20_core, name)


core = _LazyCore()
MAX_POS = 20  # tarama üst sınırı (trend20_core.K); fiilen alımı nakit sınırlar

TZ = ZoneInfo("Europe/Istanbul")
PRICES = os.path.join(HERE, "data", "prices")
SIGNALS = os.path.join(HERE, "signals.json")
PAPER = os.path.join(HERE, "paper.json")
START_CASH = 200_000.0
SLOT_TL = 50_000.0  # hisse başına alım tutarı (komisyon dahil)
COST = 0.002  # tek yön %0,2 (trend20_core.COST ile aynı)
RULES = "Giriş: kapanış>SMA100, SMA50>SMA200, XU100>SMA100 · Çıkış: kapanış<SMA100 · hisse başı 50.000 TL"
UA = {"User-Agent": "Mozilla/5.0"}


def room(cash: float) -> int:
    """Bu nakitle kaç yeni alım yapılır; son alım en az %90 dolu olmalı (45.000 TL), kırıntı alım yok."""
    return max(int((cash + SLOT_TL * 0.1) // SLOT_TL), 0)


def _notify(title: str, body: str) -> None:
    """iPhone bildirimi (CEMAPI/push/apns.py); hata olursa işi bozmaz."""
    try:
        sys.path.insert(0, os.path.join(os.path.dirname(HERE), "push"))
        import apns
        apns.safe_send(title, body, kind="trend", data={"tab": "bist", "side": "trend"})
    except Exception as e:  # noqa: BLE001
        print("bildirim gönderilemedi", e, flush=True)


def now() -> datetime:
    return datetime.now(TZ)


def _dump(path: str, obj) -> None:
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


def _load(path: str, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def load_paper() -> dict:
    return _load(PAPER, {
        "start_cash": START_CASH, "cash": START_CASH, "started": now().date().isoformat(),
        "positions": {}, "pending": [], "trades": [], "last": {},
    })


def fetch_all() -> None:
    os.makedirs(PRICES, exist_ok=True)
    p1 = int(time.time()) - 3 * 365 * 86400
    for t in [s + ".IS" for s in core.SYMS] + ["XU100.IS"]:
        u = (f"https://query1.finance.yahoo.com/v8/finance/chart/{t}?period1={p1}"
             f"&period2={int(time.time()) + 86400}&interval=1d&events=div,splits")
        for attempt in range(3):
            try:
                raw = urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=30).read().decode()
                if '"timestamp"' in raw:
                    with open(f"{PRICES}/{t}.json", "w") as f:
                        f.write(raw)
                break
            except Exception as e:  # noqa: BLE001
                if attempt == 2:
                    print("atlandı", t, e, flush=True)
                time.sleep(2)
        time.sleep(0.3)


def run_signal() -> None:
    fetch_all()
    C, O, V, xu, alive = core.load(PRICES)
    W = core.signals(C, V, xu, alive)
    bar = C.index[-1].date()
    target = W.iloc[-1] > 0
    sym = lambda c: c[:-3]  # noqa: E731
    close = {sym(c): round(float(C[c].iloc[-1]), 2) for c in C.columns if not math.isnan(C[c].iloc[-1])}
    mom = (C / C.shift(core.MOM_N) - 1).iloc[-1]
    xu_sma = float(xu.rolling(core.SMA_N).mean().iloc[-1])
    sma = C.rolling(core.SMA_N).mean().iloc[-1]

    paper = load_paper()
    held = set(paper["positions"])
    tgt = {sym(c) for c in C.columns[target]}
    sells = sorted(held - tgt)
    # satışlardan gelecek nakit dahil, parası yeten kadar yeni alım
    cash_next = paper["cash"] + sum(paper["positions"][s]["qty"] * close.get(s, 0) * (1 - COST) for s in sells)
    free = min(MAX_POS - (len(held) - len(sells)), room(cash_next))
    buys_all = sorted(tgt - held, key=lambda s: -float(mom.get(s + ".IS", 0) or 0))
    buys = buys_all[:max(free, 0)]
    keep = sorted(held & tgt)

    def row(s):
        c = s + ".IS"
        return {"symbol": s, "close": close.get(s),
                "sma100": round(float(sma.get(c)), 2) if c in sma and not math.isnan(sma.get(c)) else None,
                "mom6m": round(float(mom.get(c)) * 100, 1) if c in mom and not math.isnan(mom.get(c)) else None}

    # Nakit yetmediği için alınamayan adaylar (sıra: aday sıralaması). Yalnız kayıt/uyarı:
    # her akşam yeniden hesaplanır, nakit açılınca sıradaki yukarıdaki "buys"a kendiliğinden girer.
    before = {r["symbol"]: r for r in _load(SIGNALS, {}).get("bekleyen") or []}
    waiting = [{**row(s), "rank": i + 1, "since": before.get(s, {}).get("since") or bar.isoformat()}
               for i, s in enumerate(buys_all[len(buys):])]
    new_waiting = [r["symbol"] for r in waiting if r["symbol"] not in before]

    sig = {
        "ok": True, "algo": "Trend-20", "bar_date": bar.isoformat(),
        "generated_at": now().isoformat(timespec="seconds"),
        "xu100": round(float(xu.iloc[-1]), 2), "xu100_sma100": round(xu_sma, 2),
        "xu100_on": bool(xu.iloc[-1] > xu_sma),
        "al": [row(s) for s in buys], "sat": [row(s) for s in sells], "tut": [row(s) for s in keep],
        "slots": f"{len(keep) + len(buys)}/{len(keep) + room(cash_next)}",
        "rules": RULES,
        "bekleyen": waiting,
    }
    _dump(SIGNALS, sig)

    # bekleyen emirler: bir sonraki açılışta doldurulacak
    paper["pending"] = ([{"side": "SAT", "symbol": s, "signal_date": bar.isoformat()} for s in sells]
                        + [{"side": "AL", "symbol": s, "signal_date": bar.isoformat()} for s in buys]
                        # tek seferlik tamamlama emri: pozisyon hâlâ tutuluyorsa açılışa kadar korunur
                        + [o for o in paper["pending"] if o.get("topup") and o["symbol"] in keep])
    paper["last"].update({s: close[s] for s in held if s in close})
    paper["marked_at"] = now().isoformat(timespec="seconds")
    _dump(PAPER, paper)
    print(f"{bar} AL={buys} SAT={sells} TUT={len(keep)} XU100 {'AÇIK' if sig['xu100_on'] else 'KAPALI'}", flush=True)
    if buys or sells:
        parts = []
        if buys:
            parts.append("AL: " + ", ".join(buys))
        if sells:
            parts.append("SAT: " + ", ".join(sells))
        _notify("Trend-20 yeni sinyal", " · ".join(parts) + " — yarın 10:15 açılışta kağıtta işlenecek")
    if new_waiting:
        _notify("Trend-20: bütçe yetmiyor",
                f"{', '.join(new_waiting[:8])} için AL sinyali var, nakit yetersiz, bekliyor")


def today_open(symbol: str):
    u = f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}.IS?range=5d&interval=1d"
    j = json.loads(urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=20).read())
    r = j["chart"]["result"][0]
    ts, op = r.get("timestamp") or [], r["indicators"]["quote"][0].get("open") or []
    if not ts:
        return None
    d = datetime.fromtimestamp(ts[-1], TZ).date()
    if d != now().date() or op[-1] is None:
        return None
    return float(op[-1])


def run_fill() -> None:
    paper = load_paper()
    if not paper["pending"]:
        print("bekleyen emir yok", flush=True)
        return
    opens, left, done = {}, [], []
    for o in paper["pending"]:
        try:
            px = today_open(o["symbol"])
        except Exception as e:  # noqa: BLE001
            px = None
            print("fiyat alınamadı", o["symbol"], e, flush=True)
        if px is None:
            left.append(o)
        else:
            opens[o["symbol"]] = px
        time.sleep(0.2)
    ts = now().isoformat(timespec="seconds")
    for o in [o for o in paper["pending"] if o["side"] == "SAT" and o["symbol"] in opens]:
        p = paper["positions"].pop(o["symbol"], None)
        if not p:
            continue
        px = opens[o["symbol"]]
        proceeds = p["qty"] * px * (1 - COST)
        paper["cash"] += proceeds
        pnl = proceeds - p["cost"]
        paper["trades"].append({"symbol": o["symbol"], "qty": p["qty"], "entry_date": p["entry_date"],
                                "entry_price": p["entry_price"], "exit_date": ts[:10], "exit_price": round(px, 2),
                                "pnl": round(pnl, 2), "pnl_pct": round(pnl / p["cost"] * 100, 2)})
        done.append(f"{o['symbol']} satıldı {px:.2f} TL ({pnl / p['cost'] * 100:+.2f}%)")
    for o in [o for o in paper["pending"] if o["side"] == "AL" and o["symbol"] in opens]:
        px = opens[o["symbol"]]
        old = paper["positions"].get(o["symbol"]) if o.get("topup") else None
        if o.get("topup") and not old:
            continue
        if not old and room(paper["cash"]) < 1:
            continue
        alloc = min(SLOT_TL - (old["cost"] if old else 0), paper["cash"])
        qty = int(alloc // (px * (1 + COST)))
        if qty <= 0:
            continue
        cost = qty * px * (1 + COST)
        paper["cash"] -= cost
        if old:  # tamamlama: lot ve maliyet eklenir, giriş fiyatı ağırlıklı ortalama olur
            n = old["qty"] + qty
            old["entry_price"] = round((old["qty"] * old["entry_price"] + qty * px) / n, 2)
            old["qty"], old["cost"] = n, round(old["cost"] + cost, 2)
            paper["last"][o["symbol"]] = round(px, 2)
            done.append(f"{o['symbol']} tamamlandı {px:.2f} TL × {qty} lot (toplam {n})")
            continue
        paper["positions"][o["symbol"]] = {"qty": qty, "entry_price": round(px, 2), "entry_date": ts[:10],
                                           "cost": round(cost, 2)}
        paper["last"][o["symbol"]] = round(px, 2)
        done.append(f"{o['symbol']} alındı {px:.2f} TL × {qty} lot")
    paper["cash"] = round(paper["cash"], 2)
    paper["pending"] = left
    paper["filled_at"] = ts
    _dump(PAPER, paper)
    print(f"dolduruldu {sorted(opens)} bekleyen {len(left)} nakit {paper['cash']}", flush=True)
    if done:
        title = "Trend-20 işlem açıldı" if all("alındı" in d for d in done) else "Trend-20 kağıt işlem"
        _notify(title, " · ".join(done))


def summary() -> dict:
    """API için: portföy + son sinyal."""
    paper, sig = load_paper(), _load(SIGNALS, {"ok": False, "error": "henüz sinyal üretilmedi"})
    if sig.get("ok"):
        sig["rules"] = RULES
    pos = []
    for s, p in sorted(paper["positions"].items()):
        last = paper["last"].get(s, p["entry_price"])
        val = p["qty"] * last
        pos.append({"symbol": s, "qty": p["qty"], "entry_date": p["entry_date"], "entry_price": p["entry_price"],
                    "last": last, "value": round(val, 2), "pnl": round(val - p["cost"], 2),
                    "pnl_pct": round((val - p["cost"]) / p["cost"] * 100, 2)})
    equity = paper["cash"] + sum(x["value"] for x in pos)
    tr = paper["trades"]
    wins = sum(1 for t in tr if t["pnl"] > 0)
    return {
        "ok": True, "max_slots": min(len(pos) + room(paper["cash"]), MAX_POS), "slot_tl": SLOT_TL, "start_cash": paper["start_cash"], "started": paper.get("started"),
        "cash": round(paper["cash"], 2), "equity": round(equity, 2),
        "pnl": round(equity - paper["start_cash"], 2),
        "pnl_pct": round((equity / paper["start_cash"] - 1) * 100, 2),
        "positions": pos, "pending": paper["pending"], "bekleyen": sig.get("bekleyen") or [],
        "trades": list(reversed(tr[-100:])),
        "closed": len(tr), "win_rate": round(wins / len(tr) * 100, 1) if tr else None,
        "marked_at": paper.get("marked_at"), "filled_at": paper.get("filled_at"),
        "signals": sig,
    }


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    with open(os.path.join(HERE, ".lock"), "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        if cmd == "signal":
            run_signal()
        elif cmd == "fill":
            run_fill()
        else:
            print(json.dumps(summary(), ensure_ascii=False, indent=1)[:3000])
