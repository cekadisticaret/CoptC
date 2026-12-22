import Foundation

/// /api/mobile/bist-paper — BIST Trend-20 kağıt portföy + son sinyal.
struct BistPaperFeed: Decodable {
    let ok: Bool?
    let error: String?
    let startCash: Double?
    let started: String?
    let cash: Double?
    var equity: Double?
    var pnl: Double?
    var pnlPct: Double?
    var positions: [BistPaperPosition]?
    let pending: [BistPaperOrder]?
    let trades: [BistPaperTrade]?
    let closed: Int?
    let winRate: Double?
    let markedAt: String?
    let filledAt: String?
    let signals: BistTrendSignals?
    /// Yalnız açık pozisyonların kâr/zararı (toplam K/Z'den ayrı).
    var openPnlTl: Double?
    var openPnlPct: Double?
    var positionsValue: Double?
    let maxSlots: Int?
    let slotTl: Double?
    /// Nakit yetmediği için alınamayan AL sinyalleri (sıralı).
    let bekleyen: [BistWaitingRow]?
    let sessionOpen: Bool?
    let priceDelayMin: Int?
    /// Yalnız bist-paper-stop20: "waiting" (henüz başlamadı) · "active"
    let status: String?
    let message: String?
    var isWaiting: Bool { status == "waiting" }

    enum CodingKeys: String, CodingKey {
        case ok, error, started, cash, equity, pnl, positions, pending, trades, closed, signals, status, message
        case startCash = "start_cash"
        case pnlPct = "pnl_pct"
        case winRate = "win_rate"
        case markedAt = "marked_at"
        case filledAt = "filled_at"
        case openPnlTl = "open_pnl_tl"
        case openPnlPct = "open_pnl_pct"
        case positionsValue = "positions_value"
        case bekleyen
        case slotTl = "slot_tl"
        case maxSlots = "max_slots"
        case sessionOpen = "session_open"
        case priceDelayMin = "price_delay_min"
    }
}

struct BistTrendSignals: Decodable {
    let ok: Bool?
    let error: String?
    let barDate: String?
    let generatedAt: String?
    let xu100: Double?
    let xu100Sma100: Double?
    let xu100On: Bool?
    let al: [BistTrendRow]?
    let sat: [BistTrendRow]?
    let tut: [BistTrendRow]?
    let slots: String?
    let rules: String?

    enum CodingKeys: String, CodingKey {
        case ok, error, xu100, al, sat, tut, slots, rules
        case barDate = "bar_date"
        case generatedAt = "generated_at"
        case xu100Sma100 = "xu100_sma100"
        case xu100On = "xu100_on"
    }
}

struct BistTrendRow: Decodable, Identifiable {
    let symbol: String
    let close: Double?
    let sma100: Double?
    let mom6m: Double?

    var id: String { symbol }
}

struct BistWaitingRow: Decodable, Identifiable {
    let symbol: String
    let close: Double?
    let mom6m: Double?
    let rank: Int?
    let since: String?

    var id: String { symbol }
}

struct BistPaperPosition: Decodable, Identifiable {
    let symbol: String
    let qty: Int?
    let entryDate: String?
    let entryPrice: Double?
    var last: Double?
    var value: Double?
    var pnl: Double?
    var pnlPct: Double?
    let cost: Double?
    var lastPrice: Double?
    var lastPriceTime: String?
    var pnlTl: Double?
    /// true: seans fiyatı (gecikmeli) · false: son kayıtlı kapanış
    var live: Bool?
    /// Yalnız bist-paper-stop20: alıştan beri en yüksek kapanış, stop seviyesi, SMA100
    let peakClose: Double?
    let stopLevel: Double?
    let sma100: Double?

    var id: String { symbol }
    var price: Double? { lastPrice ?? last }
    var profit: Double? { pnlTl ?? pnl }

    enum CodingKeys: String, CodingKey {
        case symbol, qty, last, value, pnl, cost, live, sma100
        case peakClose = "peak_close"
        case stopLevel = "stop_level"
        case lastPrice = "last_price"
        case lastPriceTime = "last_price_time"
        case pnlTl = "pnl_tl"
        case entryDate = "entry_date"
        case entryPrice = "entry_price"
        case pnlPct = "pnl_pct"
    }
}

struct BistPaperOrder: Decodable, Identifiable {
    let side: String
    let symbol: String
    let signalDate: String?

    var id: String { side + symbol }

    enum CodingKeys: String, CodingKey {
        case side, symbol
        case signalDate = "signal_date"
    }
}

struct BistPaperTrade: Decodable, Identifiable {
    let symbol: String
    let qty: Int?
    let entryDate: String?
    let entryPrice: Double?
    let exitDate: String?
    let exitPrice: Double?
    let pnl: Double?
    let pnlPct: Double?

    var id: String { symbol + (entryDate ?? "") + (exitDate ?? "") }

    enum CodingKeys: String, CodingKey {
        case symbol, qty, pnl
        case entryDate = "entry_date"
        case entryPrice = "entry_price"
        case exitDate = "exit_date"
        case exitPrice = "exit_price"
        case pnlPct = "pnl_pct"
    }
}

extension BistPaperFeed {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "Europe/Istanbul")
        return f
    }()

    /// Socket'ten gelen fiyatlarla pozisyon ve portföy kâr/zararını yeniden hesaplar.
    /// Yalnız yanıttakinden eski olmayan fiyat kullanılır; maliyet sunucudan gelir (komisyon dahil).
    func applying(_ quote: (String) -> (price: Double, time: Date)?) -> BistPaperFeed {
        var out = self
        var changed = false
        let rows = (positions ?? []).map { p -> BistPaperPosition in
            guard let q = quote(p.symbol), let qty = p.qty,
                  let cost = p.cost ?? p.value.flatMap({ v in p.profit.map { v - $0 } }), cost > 0 else { return p }
            if let old = p.lastPriceTime.flatMap(Self.iso.date(from:)), q.time < old { return p }
            var n = p
            let value = Double(qty) * q.price
            n.last = q.price
            n.lastPrice = q.price
            n.lastPriceTime = Self.iso.string(from: q.time)
            n.value = value
            n.pnl = value - cost
            n.pnlTl = value - cost
            n.pnlPct = (value - cost) / cost * 100
            n.live = true
            changed = true
            return n
        }
        guard changed else { return self }
        let value = rows.reduce(0) { $0 + ($1.value ?? 0) }
        let open = rows.reduce(0) { $0 + ($1.profit ?? 0) }
        out.positions = rows
        out.positionsValue = value
        out.openPnlTl = open
        out.openPnlPct = value - open > 0 ? open / (value - open) * 100 : 0
        if let cash {
            out.equity = cash + value
            if let startCash, startCash > 0 {
                out.pnl = cash + value - startCash
                out.pnlPct = ((cash + value) / startCash - 1) * 100
            }
        }
        return out
    }
}
