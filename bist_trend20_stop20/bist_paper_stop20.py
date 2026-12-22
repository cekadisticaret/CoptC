#!/usr/bin/env python3
"""BIST "Trend-20 + %20 takip stopu" — canlı Trend-20'nin yanında ikinci KAĞIT portföy.

  python bist_paper_stop20.py plan     # hesaplar, HİÇBİR ŞEY yazmaz
  python bist_paper_stop20.py init     # aynalamayı elle dener (aynı koşullarla)
  python bist_paper_stop20.py signal   # hafta içi 18:50 TSİ — ertesi açılış emirleri
  python bist_paper_stop20.py fill     # hafta içi 10:25 TSİ — açılış fiyatından doldurma
  python bist_paper_stop20.py status

İlk "fill" çalışması, canlının 10:15 işi bitmiş ve bekleyen emri kalmamışsa canlı portföyü (nakit, lot,
ortalama alış, alış tarihi) ve alım kuralını (MAX_POS, SLOT_TL, room) BİR KEZ kopyalar. O ana kadar sinyal ve işlem üretilmez.

Canlıdan tek kural farkı: alıştan beri herhangi bir kapanış < 0,80 × (o güne kadarki en yüksek kapanış,
alış fiyatı dahil) ise ertesi açılışta tamamı satılır. Stopla satılan hisse, kapanışı bir kez SMA100
altına inene kadar yeniden alınmaz ("blocked").
Sinyal ../bist_trend20/trend20_core.py'den, fiyatlar canlı işin 18:40'ta indirdiği önbellekten gelir.
../bist_trend20 altındaki dosyalar YALNIZ OKUNUR; yazılanlar bu klasördeki state.json ve history.jsonl.
Bildirim göndermez.
"""
from __future__ import annotations

import fcntl, importlib.util, json, math, os, sys, time
from datetime import datetime
from zoneinfo import ZoneInfo

import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
LIVE = os.path.join(os.path.dirname(HERE), "bist_trend20")
STATE = os.path.join(HERE, "state.json")
HISTORY = os.path.join(HERE, "history.jsonl")
TZ = ZoneInfo("Europe/Istanbul")
CAPITAL, STOP, COST = 200_000.0, 0.20, 0.002   # alım tutarı/nakit eşiği: state (aynalamada canlıdan)


class NotReady(Exception):
    """Ön koşul sağlanmadı; hiçbir şey yazılmadı."""


def _module(name: str):
    """Canlı modülü yalnız fonksiyonları için yükle (içe aktarma dosya yazmaz)."""
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("live_" + name, os.path.join(LIVE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def now() -> datetime:
    return datetime.now(TZ)


def dump(path: str, obj) -> None:
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    os.replace(tmp, path)


def read(path: str):
    with open(path) as f:
        return json.load(f)


def load_state() -> dict:
    if not os.path.exists(STATE):
        raise NotReady("portföy henüz aynalanmadı (önce: init)")
    return read(STATE)


def load_market():
    """(kapanış, açılış, hedef semboller) — canlı işin önbelleği ve çekirdeğiyle."""
    core = _module("trend20_core")
    with open(os.path.join(LIVE, ".lock")) as lk:   # salt okunur; canlı iş indiriyorsa bitmesini bekle
        fcntl.flock(lk, fcntl.LOCK_SH)
        C, O, V, xu, alive = core.load(os.path.join(LIVE, "data", "prices"))
    W = core.signals(C, V, xu, alive)
    return C, O, {c[:-3] for c in C.columns[W.iloc[-1] > 0]}


def level(C, O, sym: str, p: dict, stop: float | None) -> dict:
    """Alıştan beri zirve ve stop, düzeltilmiş (bölünme/temettü) seride."""
    c = C[sym + ".IS"]
    c = c[c.index >= pd.Timestamp(p["entry_date"])].dropna()
    entry = p["entry_price"]
    if len(c) and str(c.index[0].date()) == p["entry_date"] and p.get("ref_open"):
        entry *= float(O[sym + ".IS"].loc[c.index[0]]) / p["ref_open"]
    peak = c.cummax().clip(lower=entry)
    hit = c[c < (1 - stop) * peak] if stop else c.iloc[:0]
    top = float(peak.iloc[-1]) if len(peak) else entry
    return {"entry": p["entry_price"], "peak": top, "stop": top * (1 - (stop or 0)) if stop else None,
            "hit": str(hit.index[0].date()) if len(hit) else None}


def room(rule: dict, cash: float) -> int:
    """Bu nakitle kaç yeni alım yapılır (canlı job.room ile aynı)."""
    return max(int((cash + rule["slot_tl"] - rule["min_buy"]) // rule["slot_tl"]), 0)


def decide(C, O, target: set, state: dict, stop: float | None = STOP) -> dict:
    sma = C.rolling(100).mean()
    held = state["positions"]
    levels, sells, blocked = {}, {}, dict(state.get("blocked") or {})
    for s, p in sorted(held.items()):
        if s + ".IS" in C:
            levels[s] = level(C, O, s, p, stop)
            levels[s].update(close=float(C[s + ".IS"].iloc[-1]), sma100=float(sma[s + ".IS"].iloc[-1]))
        if s not in target:
            sells[s] = "SMA100"          # canlıdaki çıkışın aynısı
        elif levels[s]["hit"]:
            sells[s] = "STOP20"
        if s in levels and levels[s]["hit"]:
            blocked[s] = levels[s]["hit"]
    for s, since in list(blocked.items()):
        c = s + ".IS"
        if c in C and ((C[c] < sma[c]) & (C.index >= pd.Timestamp(since))).any():
            del blocked[s]
    mom = (C / C.shift(126) - 1).iloc[-1]
    cand = sorted(target - set(held), key=lambda s: -float(mom.get(s + ".IS", 0) or 0))
    # satışlardan gelecek nakit dahil, parası yeten kadar yeni alım
    cash = state["cash"] + sum(held[s]["qty"] * round(levels[s]["close"], 2) * (1 - COST) for s in sells if s in levels)
    free = max(min(state["max_pos"] - (len(held) - len(sells)), room(state, cash)), 0)
    return {"sells": sells, "buys": [s for s in cand if s not in blocked][:free],
            "keep": sorted(set(held) - set(sells)), "blocked": blocked, "levels": levels}


def fill(state: dict, open_price, t: datetime) -> list[str]:
    """Bekleyen emirleri açılıştan işle: önce SAT, sonra AL (canlıyla aynı sıra, maliyet, lot)."""
    today, left, px, done = t.date().isoformat(), [], {}, []
    for o in state["pending"]:
        if o.get("signal_date", "") < today:
            try:
                px[o["symbol"]] = open_price(o["symbol"])
            except Exception as e:  # noqa: BLE001
                print("fiyat alınamadı", o["symbol"], e, flush=True)
        if px.get(o["symbol"]) is None:
            left.append(o)
    ready = [o for o in state["pending"] if o not in left]
    for o in [o for o in ready if o["side"] == "SAT"]:
        s, x = o["symbol"], px[o["symbol"]]
        p = state["positions"].pop(s, None)
        if not p:
            continue
        got = p["qty"] * x * (1 - COST)
        state["cash"] += got
        state["trades"].append({"symbol": s, "qty": p["qty"], "entry_date": p["entry_date"],
                                "entry_price": p["entry_price"], "exit_date": today, "exit_price": round(x, 2),
                                "pnl": round(got - p["cost"], 2), "pnl_pct": round((got / p["cost"] - 1) * 100, 2),
                                "reason": o.get("reason")})
        done.append(f"SAT {s} {x:.2f} x {p['qty']} ({o.get('reason')})")
    for o in [o for o in ready if o["side"] == "AL"]:
        s, x = o["symbol"], px[o["symbol"]]
        if s in state["positions"] or room(state, state["cash"]) < 1:
            continue
        qty = int(min(state["slot_tl"], state["cash"]) // (x * (1 + COST)))
        if qty <= 0:
            continue
        cost = qty * x * (1 + COST)
        state["cash"] -= cost
        state["positions"][s] = {"qty": qty, "entry_price": round(x, 2), "entry_date": today,
                                 "cost": round(cost, 2), "ref_open": x}
        state["last"][s] = round(x, 2)
        done.append(f"AL {s} {x:.2f} x {qty}")
    state["cash"], state["pending"] = round(state["cash"], 2), left
    if ready:
        state["filled_at"] = t.isoformat(timespec="seconds")
    return done


def live_sizing() -> dict:
    """Canlının alım kuralı (job.py: MAX_POS, SLOT_TL, room), salt okunur.

    room(nakit)'in ilk 1 döndüğü tutar en az alım nakdidir (min_buy). Kural bu üç sayıyla aynen
    üretilemiyorsa (canlıda kural biçimi değişmişse) aynalama yapılmaz.
    """
    try:
        job = _module("job")
        n, tl, live_room = job.MAX_POS, float(job.SLOT_TL), job.room
        if not (type(n) is int and n > 0 and tl > 0):
            raise ValueError(f"MAX_POS={n!r} SLOT_TL={tl!r}")
        lo, hi = 0, round(tl * 100)                 # kuruş
        while lo < hi:
            mid = (lo + hi) // 2
            lo, hi = (lo, mid) if live_room(mid / 100) >= 1 else (mid + 1, hi)
        rule = {"max_pos": n, "slot_tl": tl, "min_buy": lo / 100}
        for k in range(0, 1001):                    # 0 – 10 alımlık nakit
            for cash in (k * tl / 100, k * tl / 100 + rule["min_buy"] - 0.01):
                if live_room(cash) != room(rule, cash):
                    raise ValueError(f"room({cash:.2f}) bilinen kurala uymuyor")
    except Exception as e:  # noqa: BLE001
        raise NotReady(f"canlı alım kuralı okunamadı: {type(e).__name__} {e}") from e
    return rule


def mirror(live: dict, O, sizing: dict) -> dict:
    if float(live["start_cash"]) != CAPITAL:
        raise NotReady(f"canlı kasa henüz {live['start_cash']:.0f} TL, {CAPITAL:.0f} değil")
    if live["pending"]:
        raise NotReady(f"canlıda bekleyen emir var: {live['pending']}")
    pos = {}
    for s, p in live["positions"].items():
        day = pd.Timestamp(p["entry_date"])
        ref = float(O[s + ".IS"].loc[day]) if s + ".IS" in O and day in O.index else p["entry_price"]
        pos[s] = {**p, "ref_open": ref}
    return {"algo": "Trend-20 + %20 takip stopu", "start_cash": CAPITAL, "cash": live["cash"],
            "started": live.get("started"), "mirrored_at": now().isoformat(timespec="seconds"),
            "positions": pos, "pending": [], "trades": list(live["trades"]), "last": dict(live["last"]),
            "blocked": {}, **sizing}


def equity(s: dict) -> float:
    return round(s["cash"] + sum(p["qty"] * s["last"].get(k, p["entry_price"]) for k, p in s["positions"].items()), 2)


def live_paper() -> dict:
    return read(os.path.join(LIVE, "paper.json"))


def live_job_time() -> datetime:
    """Canlı işin son çalışma anı (kilidini her çalışmada yeniden açar → mtime değişir)."""
    return datetime.fromtimestamp(os.path.getmtime(os.path.join(LIVE, ".lock")), TZ)


def first_mirror() -> dict:
    """Canlının bugünkü 10:15 işi bitmiş ve bekleyen emri yoksa aynala; değilse NotReady."""
    if os.path.exists(STATE):
        raise NotReady("state.json zaten var; yeniden aynalanmaz")
    live, t = live_paper(), now()
    ran = live_job_time()
    filled = (live.get("filled_at") or "")[:10] == t.date().isoformat()
    if not filled and not (ran.date() == t.date() and (ran.hour, ran.minute) >= (10, 15)):
        raise NotReady(f"canlının 10:15 işi bugün çalışmamış (son çalışma {ran:%Y-%m-%d %H:%M})")
    state = mirror(live, load_market()[1], live_sizing())
    dump(STATE, state)
    print(f"AYNALANDI alım {state['slot_tl']:.0f} TL, en az nakit {state['min_buy']:.0f} TL; nakit {state['cash']} pozisyon {state['positions']}", flush=True)
    return state


def record(state: dict, bar: str) -> None:
    """Günlük karşılaştırma satırı; aynı gün tekrar çalışınca satırı yeniler."""
    rows = []
    if os.path.exists(HISTORY):
        with open(HISTORY) as f:
            rows = [r for r in map(json.loads, f) if r["bar_date"] != bar]
    rows.append({"bar_date": bar, "equity": equity(state), "live_equity": equity(live_paper()),
                 "positions": len(state["positions"])})
    with open(HISTORY + ".tmp", "w") as f:
        f.writelines(json.dumps(r) + "\n" for r in rows)
    os.replace(HISTORY + ".tmp", HISTORY)


def run_signal(write: bool = True, state: dict | None = None) -> dict:
    state = state or load_state()
    C, O, target = load_market()
    bar = str(C.index[-1].date())
    d = decide(C, O, target, state)
    print(f"{bar} AL={d['buys']} SAT={d['sells']} TUT={d['keep']} ENGELLİ={d['blocked']}")
    for s, v in d["levels"].items():
        print(f"  {s}: alış {v['entry']:.2f} zirve kapanış {v['peak']:.2f} stop {v['stop']:.2f} "
              f"SMA100 {v['sma100']:.2f} son {v['close']:.2f}", flush=True)
    if write:
        state["pending"] = ([{"side": "SAT", "symbol": s, "reason": r, "signal_date": bar} for s, r in d["sells"].items()]
                            + [{"side": "AL", "symbol": s, "signal_date": bar} for s in d["buys"]])
        state["blocked"] = d["blocked"]
        state["levels"] = {s: {k: round(v[k], 4) for k in ("peak", "stop", "sma100", "close") if not math.isnan(v[k])}
                           for s, v in d["levels"].items()}
        state["last"].update({s: round(v["close"], 2) for s, v in d["levels"].items()})
        state["bar_date"], state["marked_at"] = bar, now().isoformat(timespec="seconds")
        dump(STATE, state)
        record(state, bar)
    return d


def main(cmd: str) -> int:
    print(f"[{now():%Y-%m-%d %H:%M:%S}] {cmd}", flush=True)
    try:
        if cmd == "plan":
            if os.path.exists(STATE):
                run_signal(write=False)
            else:
                live = live_paper()
                print("not: henüz aynalanmadı; canlı pozisyonlarla deneme hesabı")
                O = load_market()[1]
                run_signal(write=False, state=mirror({**live, "start_cash": CAPITAL, "pending": []}, O, live_sizing()))
        elif cmd == "init":
            first_mirror()
        elif cmd == "signal":
            load_state()
            at = read(os.path.join(LIVE, "signals.json")).get("generated_at", "")
            if at[:10] != now().date().isoformat():
                raise NotReady(f"canlı sinyal bugün üretilmemiş (son: {at}); eski fiyatla emir yazılmadı")
            run_signal()
        elif cmd == "fill":
            state = load_state() if os.path.exists(STATE) else first_mirror()
            if not state["pending"]:
                print("bekleyen emir yok")
                return 0
            done = fill(state, _module("job").today_open, now())
            dump(STATE, state)
            print(done, "bekleyen", len(state["pending"]), "nakit", state["cash"])
        elif cmd == "status":
            s = load_state()
            print(json.dumps({**s, "equity": equity(s)}, ensure_ascii=False, indent=1))
        else:
            print(__doc__)
            return 2
    except NotReady as e:
        print("ATLANDI:", e, flush=True)
        return 3
    return 0


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else "status"
    with open(os.path.join(HERE, ".lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        sys.exit(main(command))
