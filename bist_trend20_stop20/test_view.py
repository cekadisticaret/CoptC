"""view.py testleri — ağ ve canlı dosya yok.  ../venv/bin/python -m unittest -v test_view"""
import json, os, tempfile, time, unittest
from datetime import datetime, timezone
import view as v

def day(s): return int(datetime.fromisoformat(s + "T07:00:00").replace(tzinfo=timezone.utc).timestamp())

STATE = {"start_cash": 200000.0, "cash": 180011.55, "started": "2026-12-19", "mirrored_at": "2026-12-23T10:25:04+03:00",
         "positions": {"ENERY": {"qty": 1315, "entry_price": 15.17, "entry_date": "2026-12-21", "cost": 19988.45, "ref_open": 15.17}},
         "pending": [], "trades": [], "last": {"ENERY": 15.81}, "blocked": {}, "max_pos": 20, "slot_tl": 50000.0, "min_buy": 45000.0}


class View(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); t = self.tmp.name
        self.addCleanup(self.tmp.cleanup)
        self.old = (v.STATE, v.PRICES, v._quotes, v.now)
        self.addCleanup(lambda: [setattr(v, k, x) for k, x in zip(("STATE", "PRICES", "_quotes", "now"), self.old)])
        v.STATE, v.PRICES = os.path.join(t, "state.json"), t
        v._quotes = lambda syms: {}
        v.now = lambda: datetime(2026, 12, 23, 12, 0, tzinfo=v.TZ)

    def save(self, **kw):
        with open(v.STATE, "w") as f: json.dump({**STATE, **kw}, f)

    def bars(self, closes, opens=None):
        ds = ["2026-12-18", "2026-12-21", "2026-12-22"]
        with open(os.path.join(v.PRICES, "ENERY.IS.json"), "w") as f:
            json.dump({"chart": {"result": [{"timestamp": [day(d) for d in ds], "indicators": {
                "quote": [{"close": closes, "open": opens or [15.0, 15.17, 15.9]}], "adjclose": [{"adjclose": closes}]}}]}}, f)

    def test_waiting_before_mirror(self):
        v.now = lambda: datetime(2026, 12, 22, 12, 0, tzinfo=v.TZ)
        s = v.summary()
        self.assertEqual((s["ok"], s["status"], s["message"], s["positions"]), (True, "waiting", "23.12 10:25'te başlıyor", []))

    def test_sizing_comes_from_state(self):
        # canlıdaki gibi: açık pozisyon + nakdin yettiği yeni alım, tarama sınırını aşmaz
        for cash, limit, n in ((150006.08, 20, 4), (180011.55, 20, 4), (44999.0, 20, 1), (45000.0, 20, 2), (1e6, 5, 5)):
            self.save(cash=cash, max_pos=limit); s = v.summary()
            self.assertEqual((s["max_slots"], s["slot_tl"], s["min_buy"]), (n, 50000.0, 45000.0))

    def test_waiting_has_no_sizing_yet(self):
        self.assertIsNone(v.summary()["max_slots"])

    def test_waiting_skips_weekend(self):
        v.now = lambda: datetime(2026, 12, 25, 12, 0, tzinfo=v.TZ)
        self.assertIn("28.12", v.summary()["message"])

    def test_active_values(self):
        self.save(); self.bars([18.0, 15.81, 16.0]); s = v.summary()
        self.assertEqual(s["status"], "active")
        self.assertAlmostEqual(s["equity"], 180011.55 + 1315 * 15.81, places=2)
        self.assertAlmostEqual(s["pnl"], s["equity"] - 200000, places=2)

    def test_peak_ignores_closes_before_entry(self):
        self.save(); self.bars([18.0, 15.81, 16.0]); p = v.summary()["positions"][0]
        self.assertEqual((p["peak_close"], p["stop_level"]), (16.0, 12.8))

    def test_entry_is_peak_when_closes_lower(self):
        self.save(); self.bars([18.0, 15.0, 14.9])
        self.assertEqual(v.summary()["positions"][0]["peak_close"], 15.17)

    def test_uses_levels_saved_by_signal(self):
        self.save(bar_date="2026-12-22", levels={"ENERY": {"peak": 20.0, "stop": 16.0, "sma100": 12.7, "close": 19}})
        p = v.summary()["positions"][0]
        self.assertEqual((p["peak_close"], p["stop_level"], p["sma100"]), (20.0, 16.0, 12.7))

    def test_missing_price_file_does_not_fail(self):
        self.save(); p = v.summary()["positions"][0]
        self.assertEqual((p["peak_close"], p["sma100"]), (15.17, None))

    def test_live_price_updates_total(self):
        self.save(); self.bars([18.0, 15.81, 16.0])
        ts = int(datetime(2026, 12, 23, 11, 40, tzinfo=v.TZ).timestamp())
        v._quotes = lambda syms: {"ENERY": {"price": 17.0, "ts": ts}}
        s = v.summary()
        self.assertEqual((s["positions"][0]["last_price"], s["positions"][0]["live"]), (17.0, True))
        self.assertAlmostEqual(s["equity"], 180011.55 + 1315 * 17, places=2)


class Poll(unittest.TestCase):
    def test_only_symbols_missing_from_live(self):
        old = v.symbols; v.symbols = lambda: ["ENERY", "SASA"]; self.addCleanup(setattr, v, "symbols", old)
        self.assertEqual(v.extra_symbols(["ENERY"]), ["SASA"])

    def test_no_state_means_no_symbols(self):
        old = v.STATE; v.STATE = "/nonexistent"; self.addCleanup(setattr, v, "STATE", old)
        self.assertEqual(v.symbols(), [])


if __name__ == "__main__":
    unittest.main()
