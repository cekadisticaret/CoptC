"""Birim testler — ağ yok, canlı dosyalara yazmaz.  ../venv/bin/python -m unittest -v test_stop20"""
import contextlib, io, json, os, tempfile, unittest
from datetime import datetime
import pandas as pd
import bist_paper_stop20 as m

DAYS = pd.bdate_range("2025-01-01", periods=140)


def frame(tail, base=50.0, sym="AAA"):
    """Önce sabit taban, sonunda verilen kapanışlar."""
    vals = [base] * (len(DAYS) - len(tail)) + list(tail)
    return pd.DataFrame({sym + ".IS": vals}, index=DAYS, dtype=float)


def state(C=None, n=None, entry=None, sym="AAA", **kw):
    s = {"start_cash": 200000.0, "cash": 100000.0, "positions": {}, "pending": [], "trades": [],
         "last": {}, "blocked": {}, "max_pos": 20, "slot_tl": 50000.0, "min_buy": 45000.0}
    if n:
        s["positions"][sym] = {"qty": 100, "entry_price": entry, "entry_date": str(C.index[-n].date()),
                               "cost": 100 * entry * 1.002, "ref_open": entry}
    s.update(kw)
    return s


def opens(C, entry, n):
    O = C.copy(); O.iloc[-n] = entry
    return O


class Stop(unittest.TestCase):
    def run_one(self, tail, entry, target=("AAA",), stop=0.20):
        C = frame(tail)
        return m.decide(C, opens(C, entry, len(tail)), set(target), state(C, len(tail), entry), stop=stop)

    def test_just_below_limit_sells(self):
        d = self.run_one([100, 79.99], 90)
        self.assertEqual(d["sells"], {"AAA": "STOP20"})

    def test_exactly_at_limit_holds(self):
        self.assertEqual(self.run_one([100, 80.0], 90)["sells"], {})

    def test_just_above_limit_holds(self):
        self.assertEqual(self.run_one([100, 80.01], 90)["sells"], {})

    def test_entry_price_counts_as_peak(self):
        self.assertEqual(self.run_one([90, 79.9], 100)["sells"], {"AAA": "STOP20"})

    def test_peak_before_entry_ignored(self):
        C = frame([200, 100, 95])
        d = m.decide(C, opens(C, 100, 2), {"AAA"}, state(C, 2, 100))
        self.assertEqual(d["sells"], {})

    def test_unfilled_stop_stays_triggered_after_rebound(self):
        self.assertEqual(self.run_one([100, 79, 85], 90)["sells"], {"AAA": "STOP20"})

    def test_sma_exit_when_not_in_target(self):
        self.assertEqual(self.run_one([100, 95], 90, target=())["sells"], {"AAA": "SMA100"})

    def test_stop_disabled(self):
        self.assertEqual(self.run_one([100, 70], 90, stop=None)["sells"], {})

    def test_split_does_not_trigger(self):
        # 1'e 2 bölünme: Yahoo tüm seriyi yarıya indirir, defterdeki alış 90 kalır
        C = frame([50, 48], base=25)
        d = m.decide(C, opens(C, 45, 2), {"AAA"}, state(C, 2, 90.0))
        self.assertEqual(d["sells"], {})
        self.assertAlmostEqual(d["levels"]["AAA"]["peak"], 50)

    def test_split_adjusts_entry_price_peak(self):
        C = frame([44, 35.9], base=25)
        d = m.decide(C, opens(C, 45, 2), {"AAA"}, state(C, 2, 90.0))
        self.assertAlmostEqual(d["levels"]["AAA"]["peak"], 45)
        self.assertEqual(d["sells"], {"AAA": "STOP20"})


class Reentry(unittest.TestCase):
    def test_stop_blocks_symbol(self):
        C = frame([100, 79])
        d = m.decide(C, opens(C, 90, 2), {"AAA"}, state(C, 2, 90))
        self.assertEqual(d["blocked"], {"AAA": str(C.index[-1].date())})

    def test_blocked_not_bought_while_above_sma(self):
        C = frame([100, 79, 85])
        d = m.decide(C, C, {"AAA"}, state(blocked={"AAA": str(C.index[-2].date())}))
        self.assertEqual((d["buys"], list(d["blocked"])), ([], ["AAA"]))

    def test_block_lifts_after_one_close_below_sma_even_if_run_missed(self):
        C = frame([100, 79, 20, 85])   # 20 < SMA100, o gün iş çalışmamış olsa da
        d = m.decide(C, C, {"AAA"}, state(blocked={"AAA": str(C.index[-3].date())}))
        self.assertEqual((d["buys"], d["blocked"]), (["AAA"], {}))

    def test_below_sma_before_stop_does_not_lift(self):
        C = frame([20, 100, 79, 85])
        d = m.decide(C, C, {"AAA"}, state(blocked={"AAA": str(C.index[-2].date())}))
        self.assertEqual(d["buys"], [])


class Slots(unittest.TestCase):
    def test_free_slots_go_to_best_momentum(self):
        C = pd.concat([frame([x], sym=s) for s, x in (("AAA", 60), ("BBB", 80), ("CCC", 70))], axis=1)
        d = m.decide(C, C, {"AAA", "BBB", "CCC"}, state(cash=100000.0))
        self.assertEqual(d["buys"], ["BBB", "CCC"])


RULE = {"max_pos": 20, "slot_tl": 50000.0, "min_buy": 45000.0}
JOB = """MAX_POS = 20
SLOT_TL = 50_000.0
def room(cash):
    return max(int((cash + SLOT_TL * 0.1) // SLOT_TL), 0)
"""


class CashRule(unittest.TestCase):
    """Alımı nakit sınırlar: hisse başı 50.000, nakit < 45.000 ise yeni alım yok."""
    SYMS = [f"S{i:02d}" for i in range(12)]

    def buys(self, cash, **kw):
        C = pd.concat([frame([60 + i], sym=s) for i, s in enumerate(self.SYMS)], axis=1)
        return m.decide(C, C, set(self.SYMS), state(cash=cash, **kw))["buys"]

    def test_number_of_buys_follows_cash(self):
        for cash, n in ((200000, 4), (150006.08, 3), (195000, 4), (194999.99, 3), (45000, 1), (44999.99, 0), (0, 0)):
            with self.subTest(cash):
                self.assertEqual(self.buys(cash), self.SYMS[::-1][:n])

    def test_scan_limit(self):
        self.assertEqual(len(self.buys(1e6, max_pos=5)), 5)

    def test_cash_from_todays_stop_sale_funds_a_buy(self):
        C = pd.concat([frame([100, 79], sym="AAA"), frame([60, 61], sym="BBB")], axis=1)
        s = state(C, 2, 90, cash=0.0); s["positions"]["AAA"]["qty"] = 700   # 700 x 79 = 55.300
        d = m.decide(C, opens(C, 90, 2), {"AAA", "BBB"}, s)
        self.assertEqual((d["sells"], d["buys"]), ({"AAA": "STOP20"}, ["BBB"]))

    def test_fill_stops_when_cash_below_threshold_and_drops_order(self):
        s = state(cash=150006.08, pending=[{"side": "AL", "symbol": x} for x in self.SYMS[:5]])
        m.fill(s, lambda x: 10.0, Fill.NOW)
        self.assertEqual((len(s["positions"]), s["pending"]), (3, []))
        self.assertEqual({p["qty"] for p in s["positions"].values()}, {4990})

    def test_last_buy_may_be_partial_down_to_45000(self):
        s = state(cash=46000.0, pending=[{"side": "AL", "symbol": "AAA"}])
        m.fill(s, lambda x: 10.0, Fill.NOW)
        self.assertEqual(s["positions"]["AAA"]["qty"], int(46000 // 10.02))


class LiveSizing(unittest.TestCase):
    def read(self, text):
        with tempfile.TemporaryDirectory() as t:
            if text is not None:
                with open(os.path.join(t, "job.py"), "w") as f:
                    f.write(text)
            old, m.LIVE = m.LIVE, t
            try:
                return m.live_sizing()
            finally:
                m.LIVE = old

    def test_reads_amount_limit_and_threshold(self):
        self.assertEqual(self.read(JOB), RULE)

    def test_follows_changed_values(self):
        self.assertEqual(self.read(JOB.replace("50_000", "40_000").replace("0.1", "0.2").replace("20\n", "8\n", 1)),
                         {"max_pos": 8, "slot_tl": 40000.0, "min_buy": 32000.0})

    def test_unreadable_or_unknown_rule_refuses(self):
        for bad in (None, "MAX_POS =", JOB.replace("SLOT_TL = 50_000.0", ""), JOB.replace("MAX_POS = 20", "MAX_POS = 0"),
                    JOB.replace("def room", "def oda"), JOB.replace("return max", "return 2 * max")):
            with self.subTest(bad), self.assertRaises(m.NotReady):
                self.read(bad)


class Fill(unittest.TestCase):
    NOW = datetime(2026, 1, 5, 10, 25, tzinfo=m.TZ)

    def test_buy_uses_50000_with_cost_and_whole_lots(self):
        s = state(cash=200000.0, pending=[{"side": "AL", "symbol": "AAA"}])
        m.fill(s, lambda x: 15.17, self.NOW)
        p = s["positions"]["AAA"]
        self.assertEqual(p["qty"], int(50000 // (15.17 * 1.002)))
        self.assertAlmostEqual(s["cash"], 200000 - p["qty"] * 15.17 * 1.002, places=2)

    def test_twice_same_day_trades_once(self):
        s = state(cash=200000.0, pending=[{"side": "AL", "symbol": "AAA"}])
        m.fill(s, lambda x: 10.0, self.NOW); before = json.dumps(s)
        m.fill(s, lambda x: 11.0, self.NOW)
        self.assertEqual(json.dumps(s), before)

    def test_sell_all_records_reason(self):
        C = frame([100, 79]); s = state(C, 2, 90, pending=[{"side": "SAT", "symbol": "AAA", "reason": "STOP20"}])
        m.fill(s, lambda x: 78.0, self.NOW)
        self.assertEqual((s["positions"], s["trades"][0]["reason"], s["trades"][0]["qty"]), ({}, "STOP20", 100))
        self.assertAlmostEqual(s["cash"], 100000 + 7800 * 0.998, places=2)

    def test_missing_open_stays_pending(self):
        s = state(pending=[{"side": "AL", "symbol": "AAA"}])
        m.fill(s, lambda x: None, self.NOW)
        self.assertEqual((len(s["pending"]), s["positions"]), (1, {}))

    def test_order_not_filled_on_its_signal_day(self):
        s = state(pending=[{"side": "AL", "symbol": "AAA", "signal_date": "2026-01-05"}])
        m.fill(s, lambda x: 10.0, self.NOW)
        self.assertEqual((len(s["pending"]), s["positions"]), (1, {}))


class Mirror(unittest.TestCase):
    LIVE = {"start_cash": 200000.0, "cash": 180000.0, "pending": [], "last": {"AAA": 95.0}, "trades": [],
            "positions": {"AAA": {"qty": 200, "entry_price": 90.0, "entry_date": str(DAYS[-2].date()), "cost": 18036.0}}}

    def test_copies_position_and_cash(self):
        C = frame([100, 95]); s = m.mirror(self.LIVE, opens(C, 90, 2), RULE)
        self.assertEqual({k: s[k] for k in RULE}, RULE)
        self.assertEqual(s["cash"], 180000.0)
        self.assertEqual({k: s["positions"]["AAA"][k] for k in ("qty", "entry_price", "entry_date", "cost")},
                         self.LIVE["positions"]["AAA"])

    def test_refuses_old_capital(self):
        with self.assertRaises(m.NotReady):
            m.mirror({**self.LIVE, "start_cash": 100000.0}, frame([1]), RULE)

    def test_refuses_pending_orders(self):
        with self.assertRaises(m.NotReady):
            m.mirror({**self.LIVE, "pending": [{"side": "AL", "symbol": "AAA"}]}, frame([1]), RULE)


class AutoMirror(unittest.TestCase):
    """10:25 çalışması: canlının 10:15 işi bittiyse bir kez aynala."""
    T = datetime(2026, 12, 23, 10, 25, tzinfo=m.TZ)
    RAN = datetime(2026, 12, 23, 10, 15, 5, tzinfo=m.TZ)
    DAYS = pd.to_datetime(["2026-12-18", "2026-12-21", "2026-12-22"])
    TOPUP = {"side": "AL", "symbol": "ENERY", "signal_date": "2026-12-22", "topup": True}

    def live(self, **kw):
        return {"start_cash": 200000.0, "cash": 180010.0, "pending": [], "trades": [], "last": {"ENERY": 16.4},
                "positions": {"ENERY": {"qty": 1240, "entry_price": 16.1, "entry_date": "2026-12-21", "cost": 19990.0}},
                "filled_at": "2026-12-23T10:15:05+03:00", **kw}

    def go(self, live, ran=RAN, t=None, runs=1, sizing=lambda: RULE):
        O = pd.DataFrame({"ENERY.IS": [15.0, 15.17, 15.9]}, index=self.DAYS)
        old = (m.STATE, m.live_paper, m.load_market, m.live_job_time, m.now, m.live_sizing)
        with tempfile.TemporaryDirectory() as d:
            try:
                m.STATE, m.live_paper = os.path.join(d, "s.json"), lambda: live
                m.load_market = lambda: (O, O, {"ENERY"})
                m.live_job_time, m.now, m.live_sizing = lambda: ran, lambda: t or self.T, sizing
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    codes = [m.main("fill") for _ in range(runs)]
                return codes, (m.read(m.STATE) if os.path.exists(m.STATE) else None), out.getvalue()
            finally:
                m.STATE, m.live_paper, m.load_market, m.live_job_time, m.now, m.live_sizing = old

    def test_no_pending_after_live_fill_mirrors(self):
        codes, s, _ = self.go(self.live())
        self.assertEqual((codes, s["cash"], s["positions"]["ENERY"]["qty"], s["pending"]), ([0], 180010.0, 1240, []))

    def test_pending_order_waits_and_logs(self):
        codes, s, out = self.go(self.live(pending=[self.TOPUP]))
        self.assertEqual((codes, s), ([3], None))
        self.assertIn("bekleyen emir", out)

    def test_live_fill_not_run_today_waits(self):
        y = "2026-12-22"
        codes, s, _ = self.go(self.live(filled_at=y + "T10:15:05+03:00"), ran=datetime(2026, 12, 22, 18, 40, tzinfo=m.TZ))
        self.assertEqual((codes, s), ([3], None))

    def test_live_ran_with_nothing_to_fill_mirrors(self):
        codes, s, _ = self.go(self.live(filled_at="2026-12-21T10:15:05+03:00"))
        self.assertEqual((codes, s is not None), ([0], True))

    def test_sizing_is_copied_from_live(self):
        for want in (RULE, {"max_pos": 8, "slot_tl": 40000.0, "min_buy": 32000.0}):
            _, s, _ = self.go(self.live(), sizing=lambda: want)
            self.assertEqual({k: s[k] for k in want}, want)

    def test_unreadable_sizing_waits_and_logs(self):
        def bad(): raise m.NotReady("canlı alım kuralı okunamadı")
        codes, s, out = self.go(self.live(), sizing=bad)
        self.assertEqual((codes, s), ([3], None))
        self.assertIn("okunamadı", out)

    def test_mirrors_only_once(self):
        live = self.live()
        old = m.mirror; calls = []
        m.mirror = lambda *a: calls.append(1) or old(*a)
        try:
            self.go(live, runs=2)
        finally:
            m.mirror = old
        self.assertEqual(len(calls), 1)

    def test_enery_peak_is_max_of_average_cost_and_closes_since_first_buy(self):
        _, s, _ = self.go(self.live())
        O = pd.DataFrame({"ENERY.IS": [15.0, 15.17, 15.9]}, index=self.DAYS)
        for closes, peak in (([18.0, 15.81, 16.06], 16.1), ([18.0, 15.81, 17.0], 17.0)):
            C = pd.DataFrame({"ENERY.IS": closes}, index=self.DAYS)
            self.assertAlmostEqual(m.level(C, O, "ENERY", s["positions"]["ENERY"], 0.20)["peak"], peak)


class Files(unittest.TestCase):
    @staticmethod
    def text(path):
        with open(path) as f:
            return f.read()

    def test_signal_twice_gives_one_order_and_plan_writes_nothing(self):
        C = frame([100, 79]); old = (m.STATE, m.HISTORY, m.load_market)
        with tempfile.TemporaryDirectory() as t:
            try:
                m.STATE, m.HISTORY = os.path.join(t, "s.json"), os.path.join(t, "h.jsonl")
                m.load_market = lambda: (C, opens(C, 90, 2), {"AAA"})
                m.dump(m.STATE, state(C, 2, 90)); raw = self.text(m.STATE)
                with contextlib.redirect_stdout(io.StringIO()):
                    m.run_signal(write=False)
                    self.assertEqual((self.text(m.STATE), os.listdir(t)), (raw, ["s.json"]))
                    m.run_signal(); m.run_signal()
                s = json.loads(self.text(m.STATE))
                self.assertEqual([(o["side"], o["symbol"], o["reason"]) for o in s["pending"]], [("SAT", "AAA", "STOP20")])
            finally:
                m.STATE, m.HISTORY, m.load_market = old


if __name__ == "__main__":
    unittest.main()
