"""Trend-20 + %20 stop portföyünün uygulama görünümü — YALNIZ OKUR (state.json'a ve canlı portföye yazmaz).

summary(): /api/mobile/bist-paper-stop20 yanıtı (bist-paper ile aynı biçim + zirve kapanış, stop, SMA100).
poll(live): coptc-price-ws için, canlı portföyde olmayan hisselerin fiyatı.
pandas kullanmaz: gunicorn içinde eşzamanlı ilk import kilitlenmesin.
"""
from __future__ import annotations

import importlib.util, json, os
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
LIVE = os.path.join(os.path.dirname(HERE), "bist_trend20")
STATE = os.path.join(HERE, "state.json")
PRICES = os.path.join(LIVE, "data", "prices")
TZ = ZoneInfo("Europe/Istanbul")
STOP, CAPITAL = 0.20, 200_000.0   # bist_paper_stop20.py ile aynı
NAME = "Trend-20 + %20 stop"


def now() -> datetime:
    return datetime.now(TZ)


def _live_price(own_cache: bool):
    """bist_trend20/live_price.py; own_cache → önbellek ve kilidi bu klasörde ayrı bir kopya."""
    spec = importlib.util.spec_from_file_location("stop20_live_price", os.path.join(LIVE, "live_price.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    if own_cache:
        mod.CACHE, mod.LOCK = os.path.join(HERE, "live_prices.json"), os.path.join(HERE, ".live.lock")
    return mod


def _state() -> dict | None:
    try:
        with open(STATE) as f:
            return json.load(f)
    except FileNotFoundError:
        return None


def symbols() -> list[str]:
    return sorted((_state() or {}).get("positions") or {})


def extra_symbols(live) -> list[str]:
    return [s for s in symbols() if s not in set(live)]


def poll(live) -> dict:
    mod, syms = _live_price(True), extra_symbols(live)
    mod.open_symbols = lambda: syms
    return mod.poll() if syms else {}


def _quotes(syms: list[str]) -> dict:
    """Canlı portföyde de olan hisse için onun önbelleği kullanılır: iki kartta aynı fiyat görünsün."""
    shared = _live_price(False)
    live = shared.open_symbols()
    rest = [s for s in syms if s not in live]
    out = {s: r for s, r in shared.prices(live).items() if s in syms}
    return {**out, **(_live_price(True).prices(rest) if rest else {})}


def _bars(sym: str) -> list[tuple]:
    """[(gün, düzeltilmiş açılış, düzeltilmiş kapanış)] — trend20_core.load ile aynı düzeltme."""
    with open(os.path.join(PRICES, sym + ".IS.json")) as f:
        r = json.load(f)["chart"]["result"][0]
    q = r["indicators"]["quote"][0]
    adj = (r["indicators"].get("adjclose") or [{}])[0].get("adjclose") or q["close"]
    rows = {}
    for t, o, c, a in zip(r["timestamp"], q["open"], q["close"], adj):
        if c and a:
            rows[datetime.fromtimestamp(t, timezone.utc).date().isoformat()] = ((o or c) * a / c, a)
    return [(d, *x) for d, x in sorted(rows.items())]


def _levels(state: dict, sym: str, p: dict) -> dict:
    saved = (state.get("levels") or {}).get(sym)
    if saved and p["entry_date"] <= state.get("bar_date", ""):
        return {"peak_close": round(saved["peak"], 2), "stop_level": round(saved["stop"], 2),
                "sma100": round(saved["sma100"], 2) if saved.get("sma100") else None}
    # Aynalama/alım ile ilk 18:50 sinyali arası: aynı hesabı fiyat önbelleğinden yap
    entry, sma, closes = p["entry_price"], None, []
    try:
        bars = _bars(sym)
        since = [b for b in bars if b[0] >= p["entry_date"]]
        closes = [b[2] for b in since]
        if since and since[0][0] == p["entry_date"] and p.get("ref_open"):
            entry *= since[0][1] / p["ref_open"]
        if len(bars) >= 100:
            sma = round(sum(b[2] for b in bars[-100:]) / 100, 2)
    except (OSError, ValueError, KeyError, IndexError):
        pass
    peak = max([entry, *closes])
    return {"peak_close": round(peak, 2), "stop_level": round(peak * (1 - STOP), 2), "sma100": sma}


def _next_run() -> str:
    t = now()
    d = t if (t.hour, t.minute) < (10, 25) else t + timedelta(days=1)
    while d.weekday() > 4:
        d += timedelta(days=1)
    return f"{d:%d.%m} 10:25'te başlıyor"


def _max_slots(st: dict) -> int:
    """Canlı özetle aynı: açık pozisyon + nakdin yettiği yeni alım (bist_paper_stop20.room)."""
    n = max(int((st["cash"] + st["slot_tl"] - st["min_buy"]) // st["slot_tl"]), 0)
    return min(len(st["positions"]) + n, st["max_pos"])


def summary() -> dict:
    st = _state()
    base = {"ok": True, "algo": NAME, "stop_pct": STOP * 100,
            # alım kuralı aynalamada canlıdan kopyalanır; öncesinde bilinmez
            "max_slots": _max_slots(st) if st else None,
            "slot_tl": (st or {}).get("slot_tl"), "min_buy": (st or {}).get("min_buy")}
    if st is None:
        return {**base, "status": "waiting", "message": _next_run(), "start_cash": CAPITAL,
                "positions": [], "pending": [], "trades": []}
    pos = []
    for s, p in sorted(st["positions"].items()):
        last = st["last"].get(s, p["entry_price"])
        val = p["qty"] * last
        pos.append({"symbol": s, "qty": p["qty"], "entry_date": p["entry_date"], "entry_price": p["entry_price"],
                    "last": last, "value": round(val, 2), "pnl": round(val - p["cost"], 2),
                    "pnl_pct": round((val / p["cost"] - 1) * 100, 2), **_levels(st, s, p)})
    out = {**base, "status": "active", "start_cash": st["start_cash"], "started": st.get("started"),
           "mirrored_at": st.get("mirrored_at"), "cash": round(st["cash"], 2), "positions": pos,
           "pending": st["pending"], "trades": list(reversed(st["trades"][-100:])), "closed": len(st["trades"]),
           "blocked": sorted(st.get("blocked") or {}),
           # aynalanan "last" önceki kapanıştan gelir; ilk sinyale kadar fiyat zamanı bilinmiyor
           "marked_at": st.get("marked_at"), "filled_at": st.get("filled_at")}
    mod = _live_price(False)
    mod.prices = _quotes
    return mod.enrich(out)


if __name__ == "__main__":
    print(json.dumps(summary(), ensure_ascii=False, indent=1))
