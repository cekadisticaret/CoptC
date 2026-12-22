"""Stop kapalıyken canlı job.run_signal/run_fill ile gün gün aynı emirleri ve defteri veriyor mu?
Canlı kodu geçici klasördeki defterle çalıştırır; canlı dosyalara yazmaz.  python parity_check.py [gün] [slot] [tutar]"""
import contextlib, io, json, os, sys, tempfile
from datetime import datetime
import bist_paper_stop20 as m

n = int(sys.argv[1]) if len(sys.argv) > 1 else 120
job, core = m._module("job"), m._module("trend20_core")
if len(sys.argv) > 3:   # yalnız bu süreçteki kopyada
    job.MAX_POS, job.SLOT_TL = int(sys.argv[2]), float(sys.argv[3])
D = core.load(os.path.join(m.LIVE, "data", "prices"))
C, O = D[0], D[1]
days, clock = len(C), {}
FULL = core.signals(D[0], D[2], D[3], D[4])
for k in (days - n, days - n // 2, days - 5):   # sinyal nedensel: o güne kadarki veriyle aynı sonuç
    sub = [x.iloc[:k + 1] for x in D]
    assert core.signals(sub[0], sub[2], sub[3], sub[4]).equals(FULL.iloc[:k + 1]), k
with tempfile.TemporaryDirectory() as tmp:
    job.HERE, job.PAPER, job.SIGNALS = tmp, tmp + "/paper.json", tmp + "/signals.json"
    job.fetch_all = lambda: None
    job._notify = lambda *a: None
    job.time.sleep = lambda s: None
    job.now = lambda: clock["t"]
    job.today_open = lambda s: clock["o"][s + ".IS"]
    class Core:
        K, SMA_N, MOM_N = core.K, core.SMA_N, core.MOM_N
        load = staticmethod(lambda _: tuple(x.iloc[:clock["i"] + 1] for x in D))
        signals = staticmethod(lambda c, *a: FULL.iloc[:len(c)])
    job.core = Core
    mine = {"cash": m.CAPITAL, "positions": {}, "pending": [], "trades": [], "last": {}, "blocked": {},
            "max_slots": job.MAX_POS, "slot_tl": job.SLOT_TL}
    al = sat = bad = 0
    for i in range(days - n, days):
        clock["i"], day = i, C.index[i]
        clock["o"] = {c: float(O[c].iloc[i]) for c in O.columns}
        clock["t"] = datetime(day.year, day.month, day.day, 10, 15, tzinfo=m.TZ)
        with contextlib.redirect_stdout(io.StringIO()):
            if i > days - n:
                job.run_fill(); m.fill(mine, job.today_open, clock["t"])
            job.run_signal()
        Ci, Oi, *_ = Core.load(None)
        W = FULL.iloc[:i + 1]
        d = m.decide(Ci, Oi, {c[:-3] for c in Ci.columns[W.iloc[-1] > 0]}, mine, stop=None)
        bar = str(day.date())
        mine["pending"] = [{"side": "SAT", "symbol": s, "reason": r, "signal_date": bar} for s, r in d["sells"].items()] \
            + [{"side": "AL", "symbol": s, "signal_date": bar} for s in d["buys"]]
        mine["last"].update({s: round(v["close"], 2) for s, v in d["levels"].items()})
        live = m.read(job.PAPER)
        key = lambda p: ([(o["side"], o["symbol"]) for o in p["pending"]],
                         {s: (x["qty"], x["cost"]) for s, x in p["positions"].items()}, round(p["cash"], 2))
        al += len(d["buys"]); sat += len(d["sells"])
        if key(live) != key(mine):
            bad += 1
            if bad < 4: print("FARK", bar, key(live), key(mine))
print(f"{C.index[-n].date()} → {C.index[-1].date()}: {n} gün, {job.MAX_POS}x{job.SLOT_TL:.0f} TL, AL {al}, SAT {sat}, farklı gün {bad}")
sys.exit(bool(bad))
