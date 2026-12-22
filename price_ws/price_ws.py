#!/usr/bin/env python3
"""CoptC anlık kripto fiyatı: Binance USDT-M mark fiyat akışı → uygulamaya WebSocket.

Binance:  wss://fstream.binance.com/market/ws/!markPrice@arr@1s  (tüm kontratlar, saniyede bir)
          (eski /ws/ yolu artık veri göndermiyor; eski coptc-binance-ws servisleri bu yüzden çöküyordu)
Uygulama: ws://127.0.0.1:8095  (nginx: wss://macanaliz.online/coptc-ws/)
  istemci gönderir: {"sub": ["BTC", "ETH", "PEPE", ...]}   (base adı; 1000PEPE → PEPE, fiyat /1000)
  sunucu her saniye: {"t": 1797..., "p": {"BTC": 47059.5, ...}}   yalnız abone olunanlar
BIST Trend-20 açık pozisyonları (Yahoo, ~15 dk gecikmeli; seansta 30 sn'de bir):
  {"sub": ["BIST:ENERY"]} → {"t":…, "p": {"BIST:ENERY": 16.09}, "bt": {"BIST:ENERY": <fiyatın unix zamanı>}}
Ayrıca her 5 sn'de prices.json yazar (diğer işler okuyabilsin).
"""
from __future__ import annotations

import asyncio, importlib.util, json, logging, os, signal, sys, time

import websockets

HERE = os.path.dirname(os.path.abspath(__file__))
SNAP = os.path.join(HERE, "prices.json")
SRC = os.getenv("PRICE_WS_SRC") or "wss://fstream.binance.com/market/ws/!markPrice@arr@1s"
HOST, PORT = "127.0.0.1", int(os.getenv("PRICE_WS_PORT") or "8095")
MAX_SUB = 300
BIST_DIR = os.getenv("BIST_TREND20_DIR") or os.path.join(os.path.dirname(HERE), "bist_trend20")
STOP20_VIEW = os.path.join(os.path.dirname(BIST_DIR), "bist_trend20_stop20", "view.py")
BIST_EVERY = 30

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("price_ws")

prices: dict[str, float] = {}
bist: dict[str, dict] = {}  # "BIST:ENERY" → {"price", "ts"}; prices.json'a yazılmaz
last_src = 0.0
clients: dict = {}


def _base(sym: str):
    if not sym.endswith("USDT"):
        return None, 1.0
    b = sym[:-4]
    if b.startswith("1000000"):
        return b[7:], 1e-6
    if b.startswith("1000"):
        return b[4:], 1e-3
    return b, 1.0


async def binance_loop() -> None:
    global last_src
    delay = 1
    while True:
        try:
            async with websockets.connect(SRC, open_timeout=15, ping_interval=20, ping_timeout=20, max_size=2**23) as ws:
                log.info("Binance bağlandı")
                delay = 1
                while True:
                    raw = await asyncio.wait_for(ws.recv(), timeout=30)
                    for r in json.loads(raw):
                        b, k = _base(r.get("s", ""))
                        if b:
                            try:
                                prices[b] = float(r["p"]) * k
                            except (KeyError, ValueError):
                                pass
                    last_src = time.time()
        except Exception as e:  # noqa: BLE001
            log.warning("Binance bağlantısı koptu: %s %s — %ss sonra tekrar", type(e).__name__, str(e)[:120], delay)
            await asyncio.sleep(delay)
            delay = min(delay * 2, 60)


def _stop20_poll(live: list[str]) -> dict:
    """İkinci kağıt portföyün (Trend-20 + %20 stop) canlıda olmayan hisseleri; hata canlıyı etkilemez."""
    try:
        spec = importlib.util.spec_from_file_location("bist_stop20_view", STOP20_VIEW)
        view = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(view)
        return view.poll(live)
    except Exception as e:  # noqa: BLE001
        log.warning("stop20 fiyatı alınamadı: %s %s", type(e).__name__, str(e)[:120])
        return {}


async def bist_loop() -> None:
    """Açık BIST pozisyonlarının fiyatı; hata olursa kripto akışı etkilenmez."""
    global bist
    mod = None
    while True:
        try:
            if mod is None:
                if BIST_DIR not in sys.path:
                    sys.path.append(BIST_DIR)
                import live_price as mod
            rows = await asyncio.to_thread(mod.poll)
            rows = {**await asyncio.to_thread(_stop20_poll, mod.open_symbols()), **rows}
            bist = {f"BIST:{s}": r for s, r in rows.items()}
        except Exception as e:  # noqa: BLE001
            log.warning("BIST fiyatı alınamadı: %s %s", type(e).__name__, str(e)[:120])
        await asyncio.sleep(BIST_EVERY)


def payload(subs) -> str:
    out = {"t": int(last_src), "p": {s: prices[s] for s in subs if s in prices}}
    b = {s: bist[s] for s in subs if s in bist}
    if b:
        out["p"].update({s: r["price"] for s, r in b.items()})
        out["bt"] = {s: r["ts"] for s, r in b.items()}
    return json.dumps(out)


async def handler(ws) -> None:
    clients[ws] = set()
    log.info("istemci bağlandı (%d)", len(clients))
    try:
        async for msg in ws:
            try:
                j = json.loads(msg)
                subs = [str(s).upper()[:20] for s in (j.get("sub") or [])][:MAX_SUB]
                clients[ws] = set(subs)
                await ws.send(payload(clients[ws]))
            except Exception:  # noqa: BLE001
                pass
    except websockets.ConnectionClosed:
        pass
    finally:
        clients.pop(ws, None)
        log.info("istemci ayrıldı (%d)", len(clients))


async def broadcast_loop() -> None:
    n = 0
    while True:
        await asyncio.sleep(1)
        n += 1
        t = int(last_src)
        for ws, subs in list(clients.items()):
            if not subs:
                continue
            try:
                await ws.send(payload(subs))
            except Exception:  # noqa: BLE001
                pass
        if n % 5 == 0 and prices:
            try:
                tmp = SNAP + ".tmp"
                with open(tmp, "w") as f:
                    json.dump({"t": t, "p": prices}, f)
                os.replace(tmp, SNAP)
            except Exception as e:  # noqa: BLE001
                log.warning("prices.json yazılamadı: %s", e)
        if n % 60 == 0 and time.time() - last_src > 90:
            log.error("Binance verisi %ds'dir gelmiyor", int(time.time() - last_src))


async def main() -> None:
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for s in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(s, stop.set)
    async with websockets.serve(handler, HOST, PORT, ping_interval=20, ping_timeout=20, max_size=65536):
        log.info("yayın %s:%d", HOST, PORT)
        tasks = [asyncio.create_task(binance_loop()), asyncio.create_task(broadcast_loop()),
                 asyncio.create_task(bist_loop())]
        await stop.wait()
        for t in tasks:
            t.cancel()


if __name__ == "__main__":
    asyncio.run(main())
