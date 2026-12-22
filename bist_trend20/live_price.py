"""Açık pozisyonların anlık fiyatı (Yahoo, BIST için ~15 dk gecikmeli) — yalnız gösterim.

paper.json'a yazmaz; al/sat kuralı ve cron işleri bu fiyatı kullanmaz.
- Önbellek live_prices.json: seans içinde 3 dk, dışında 30 dk (coptc-price-ws seansta 30 sn'de bir tazeler).
- Aynı anda tek yenileme (dosya kilidi, beklemesiz); diğer istekler eldeki fiyatı alır.
- İstek en çok WAIT saniye bekler; Yahoo yavaşsa yenileme arkada sürer.
"""
from __future__ import annotations

import fcntl, json, os, threading, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "live_prices.json")
LOCK = os.path.join(HERE, ".live.lock")
TZ = ZoneInfo("Europe/Istanbul")
TTL_OPEN, TTL_CLOSED, RETRY = 180, 1800, 60
WAIT, TIMEOUT = 1.2, 4
UA = {"User-Agent": "Mozilla/5.0"}


def in_session(t: datetime | None = None) -> bool:
    """10:00–18:10 seansı + ~15 dk gecikmeli kapanış fiyatının düşmesi için pay."""
    t = t or datetime.now(TZ)
    return t.weekday() < 5 and 9 * 60 + 55 <= t.hour * 60 + t.minute <= 18 * 60 + 35


def _read() -> dict:
    try:
        with open(CACHE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _fetch(symbol: str):
    u = f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}.IS?range=1d&interval=1d"
    try:
        with urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=TIMEOUT) as r:
            m = json.loads(r.read())["chart"]["result"][0]["meta"]
        px, ts = float(m["regularMarketPrice"]), int(m["regularMarketTime"])
        return symbol, ({"price": round(px, 4), "ts": ts} if px > 0 else None)
    except Exception:  # noqa: BLE001 — bir hisse alınamazsa eski fiyatı kalır
        return symbol, None


def refresh(symbols: list[str]) -> None:
    try:
        with open(LOCK, "w") as lk:
            try:
                fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                return
            with ThreadPoolExecutor(max_workers=5) as ex:
                got = dict(ex.map(_fetch, symbols))
            old, t = _read(), time.time()
            out = {}
            for s in symbols:
                row = got[s] or {k: v for k, v in (old.get(s) or {}).items() if k in ("price", "ts")}
                out[s] = {**row, "checked": t, "ok": got[s] is not None}
            tmp = CACHE + ".tmp"
            with open(tmp, "w") as f:
                json.dump(out, f)
            os.replace(tmp, CACHE)
    except Exception as e:  # noqa: BLE001
        print("bist live_price:", e, flush=True)


def _stale(row: dict | None) -> bool:
    if not row:
        return True
    ttl = (TTL_OPEN if in_session() else TTL_CLOSED) if row.get("ok") else RETRY
    return time.time() - row.get("checked", 0) > ttl


def prices(symbols: list[str]) -> dict:
    """{sembol: {"price", "ts"}} — bulunamayan sembol sözlükte olmaz."""
    if not symbols:
        return {}
    cache = _read()
    if any(_stale(cache.get(s)) for s in symbols):
        th = threading.Thread(target=refresh, args=(list(symbols),), name="bist-live-price", daemon=True)
        th.start()
        th.join(WAIT)
        cache = _read()
    return {s: cache[s] for s in symbols if (cache.get(s) or {}).get("price")}


def open_symbols() -> list[str]:
    """Kağıt portföydeki açık semboller (paper.json yalnız okunur)."""
    with open(os.path.join(HERE, "paper.json")) as f:
        return sorted(json.load(f).get("positions") or {})


def poll() -> dict:
    """coptc-price-ws için: seansta her çağrıda, seans dışında yalnız bayatsa Yahoo'ya gider."""
    syms = open_symbols()
    if syms and (in_session() or any(_stale(_read().get(s)) for s in syms)):
        refresh(syms)
    cache = _read()
    return {s: cache[s] for s in syms if (cache.get(s) or {}).get("price")}


def _iso(ts: float) -> str:
    return datetime.fromtimestamp(ts, TZ).isoformat(timespec="seconds")


def enrich(s: dict) -> dict:
    """job.summary() çıktısına anlık fiyat ve kâr/zarar ekler (yalnız yanıt; portföy dosyası değişmez).

    Kâr/zarar alış komisyonu dahil maliyete göredir (summary ile aynı hesap).
    """
    pos = s.get("positions") or []
    live = prices([p["symbol"] for p in pos])
    # Kayıtlı fiyatın zamanı: son işaretleme (18:40) ya da alımın yapıldığı an
    marks = [x for x in (s.get("marked_at"), s.get("filled_at")) if x]
    mark = max(marks) if marks else None
    cost_sum = 0.0
    for p in pos:
        cost = p["value"] - p["pnl"]
        px, when, is_live = p["last"], mark, False
        row = live.get(p["symbol"])
        if row and (not mark or _iso(row["ts"])[:10] >= mark[:10]):
            px, when, is_live = round(row["price"], 2), _iso(row["ts"]), True
        value = p["qty"] * px
        pnl = value - cost
        p.update({
            "last": px, "value": round(value, 2), "pnl": round(pnl, 2),
            "pnl_pct": round(pnl / cost * 100, 2) if cost else 0.0,
            "cost": round(cost, 2), "last_price": px, "last_price_time": when,
            "pnl_tl": round(pnl, 2), "live": is_live,
        })
        cost_sum += cost
    value_sum = sum(p["value"] for p in pos)
    equity = s["cash"] + value_sum
    s.update({
        "equity": round(equity, 2), "pnl": round(equity - s["start_cash"], 2),
        "pnl_pct": round((equity / s["start_cash"] - 1) * 100, 2),
        "positions_value": round(value_sum, 2),
        "open_pnl_tl": round(value_sum - cost_sum, 2),
        "open_pnl_pct": round((value_sum / cost_sum - 1) * 100, 2) if cost_sum else 0.0,
        "session_open": in_session(), "price_delay_min": 15,
    })
    return s
