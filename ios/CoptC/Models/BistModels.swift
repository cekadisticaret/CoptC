import Foundation

enum BistSide: String, CaseIterable, Identifiable, Hashable {
    case trend
    case up
    case down
    case wait

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trend: return "Trend-20"
        case .up: return "Yükselecek"
        case .down: return "Düşecek"
        case .wait: return "Yakın"
        }
    }

    var apiSide: String { rawValue }
}

struct BistFeed: Decodable {
    let ok: Bool?
    let error: String?
    let side: String?
    let scan: BistScan?

    var rows: [BistRow] { scan?.rows ?? [] }
    var subtitle: String { scan?.note ?? "BIST 100 · 1 saat" }
    var updated: String? { scan?.updated }
    var session: Bool? { scan?.session }
    var isWarming: Bool { scan?.warming == true }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        side = try c.decodeIfPresent(String.self, forKey: .side)
        scan = try c.decodeIfPresent(BistScan.self, forKey: .scan)
    }

    private enum CodingKeys: String, CodingKey {
        case ok, error, side, scan
    }
}

struct BistScan: Decodable {
    let ok: Bool?
    let tf: String?
    let n: Int?
    let updated: String?
    let session: Bool?
    let note: String?
    let warming: Bool?
    let rows: [BistRow]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok)
        tf = try c.decodeIfPresent(String.self, forKey: .tf)
        n = JSONFlex.int(c, .n)
        updated = try c.decodeIfPresent(String.self, forKey: .updated)
        session = try c.decodeIfPresent(Bool.self, forKey: .session)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        warming = try c.decodeIfPresent(Bool.self, forKey: .warming)
        rows = (try? c.decode([BistRow].self, forKey: .rows)) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case ok, tf, n, updated, session, note, warming, rows
    }

}

struct BistRow: Decodable, Identifiable, Hashable {
    let symbol: String
    let name: String
    let price: Double?
    let chg: Double?
    let chg1h: Double?
    let signal: String?
    let side: String?
    let quality: Int?
    let rsi: Double?
    let emaGap: Double?
    let sl: Double?
    let tp: Double?
    let guidance: String?

    var id: String { symbol }

    var isLong: Bool {
        let s = (signal ?? "").uppercased()
        return s == "AL" || s == "LONG" || side == "up"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = (try? c.decode(String.self, forKey: .symbol)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? symbol
        price = JSONFlex.num(c, .price)
        chg = JSONFlex.num(c, .chg)
        chg1h = JSONFlex.num(c, .chg1h) ?? JSONFlex.num(c, .chg_1h)
        signal = try c.decodeIfPresent(String.self, forKey: .signal)
        side = try c.decodeIfPresent(String.self, forKey: .side)
        quality = JSONFlex.int(c, .quality)
        rsi = JSONFlex.num(c, .rsi)
        emaGap = JSONFlex.num(c, .emaGap) ?? JSONFlex.num(c, .ema_gap)
        sl = JSONFlex.num(c, .sl)
        tp = JSONFlex.num(c, .tp)
        guidance = try c.decodeIfPresent(String.self, forKey: .guidance)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol, name, price, chg, signal, side, quality, rsi, sl, tp, guidance
        case chg1h, chg_1h
        case emaGap, ema_gap
    }


}
