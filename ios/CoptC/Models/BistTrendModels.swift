import Foundation

/// /api/mobile/bist-paper — BIST Trend-20 kağıt portföy + son sinyal.
struct BistPaperFeed: Decodable {
    let ok: Bool?
    let error: String?
    let startCash: Double?
    let started: String?
    let cash: Double?
    let equity: Double?
    let pnl: Double?
    let pnlPct: Double?
    let positions: [BistPaperPosition]?
    let pending: [BistPaperOrder]?
    let trades: [BistPaperTrade]?
    let closed: Int?
    let winRate: Double?
    let markedAt: String?
    let filledAt: String?
    let signals: BistTrendSignals?

    enum CodingKeys: String, CodingKey {
        case ok, error, started, cash, equity, pnl, positions, pending, trades, closed, signals
        case startCash = "start_cash"
        case pnlPct = "pnl_pct"
        case winRate = "win_rate"
        case markedAt = "marked_at"
        case filledAt = "filled_at"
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

struct BistPaperPosition: Decodable, Identifiable {
    let symbol: String
    let qty: Int?
    let entryDate: String?
    let entryPrice: Double?
    let last: Double?
    let value: Double?
    let pnl: Double?
    let pnlPct: Double?

    var id: String { symbol }

    enum CodingKeys: String, CodingKey {
        case symbol, qty, last, value, pnl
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
