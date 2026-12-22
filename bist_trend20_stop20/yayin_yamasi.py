"""Sunucu dosyalarına gösterim yaması (güncel dosyanın üstüne).  python yama.py dashboard.py price_ws.py  (yerinde yazar)"""
import sys
def patch(path, pairs):
    s = open(path).read()
    for a, b in pairs:
        if b in s: raise SystemExit(f"{path}: yama zaten uygulanmış")
        if s.count(a) != 1: raise SystemExit(f"{path}: çapa {s.count(a)} kez bulundu: {a[:60]!r}")
        s = s.replace(a, b)
    compile(s, path, "exec")
    open(path, "w").write(s); print("yamalandı", path)
A = '@app.route("/api/mobile/bist-trend")\n'
dash = [(A, '''def _bist_stop20():
    """Trend-20 + %20 stop görünümü (salt okunur)."""
    import importlib.util
    path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bist_trend20_stop20", "view.py")
    spec = importlib.util.spec_from_file_location("bist_stop20_view", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@app.route("/api/mobile/bist-paper-stop20")
@guard
def api_mobile_bist_paper_stop20():
    """iOS BIST Ajan — ikinci kağıt portföy (Trend-20 + %20 stop)."""
    try:
        return jsonify(_bist_stop20().summary())
    except Exception as e:
        return jsonify({"ok": False, "error": str(e)[:160]})


''' + A)]
ws = [('BIST_EVERY = 30\n', '''STOP20_VIEW = os.path.join(os.path.dirname(BIST_DIR), "bist_trend20_stop20", "view.py")
BIST_EVERY = 30
'''),
('async def bist_loop() -> None:\n', '''def _stop20_poll(live: list[str]) -> dict:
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
'''),
('            rows = await asyncio.to_thread(mod.poll)\n', '''            rows = await asyncio.to_thread(mod.poll)
            rows = {**await asyncio.to_thread(_stop20_poll, mod.open_symbols()), **rows}
'''),
('import asyncio, json, logging,', 'import asyncio, importlib.util, json, logging,')]
patch(sys.argv[1], dash); patch(sys.argv[2], ws)
