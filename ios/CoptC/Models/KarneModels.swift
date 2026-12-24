import Foundation

/// /api/mobile/karne — bütün kağıt portföyler aynı günden, aynı çizgiden. Yüzdeler başlangıca göre.
struct KarneFeed: Decodable {
    let ok: Bool?
    let error: String?
    let an: String?
    let gun: Int?
    let modeller: [KarneModel]?
    let olcutler: [KarneRef]?
}

enum KarneUnit: String, CaseIterable, Hashable {
    case usdt = "USDT"
    case tl = "TL"
    var title: String { self == .usdt ? "Kripto (USDT)" : "Borsa ve varlık (TL)" }
}

/// Sunucudaki ["2026-12-25", -0.04] çifti.
struct KarnePoint: Decodable, Equatable {
    let day: String
    let pct: Double

    init(day: String, pct: Double) {
        self.day = day
        self.pct = pct
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        day = try c.decode(String.self)
        pct = try c.decode(Double.self)
    }
}

struct KarnePosition: Decodable {
    let ad: String
    let yon: String?
    let tutar: Double?
    let kz: Double?

    var title: String {
        let names = ["altin": "Altın", "dolar": "Dolar", "bist": "BIST 100", "sp": "S&P 500"]
        return (names[ad] ?? ad) + (yon == "SHORT" ? " (SHORT)" : "")
    }
}

struct KarneModel: Decodable, Identifiable {
    let id: String
    let ad: String
    let birim: String
    let fikir: String?
    let kural: String?
    let test: String?
    let yeni: Bool?
    let getiri: Double?
    let gercekDusus: Double?
    let gun: Int?
    let sans: Double?
    let islem: Int?
    let not: String?
    let hata: String?
    let poz: [KarnePosition]?
    let egri: [KarnePoint]?

    enum CodingKeys: String, CodingKey {
        case id, ad, birim, fikir, kural, test, yeni, getiri, gun, sans, islem, not, hata, poz, egri
        case gercekDusus = "gercek_dusus"
    }

    /// Getiri, modelin kendiliğinden oynayabileceği aralığın içinde mi?
    var withinLuck: Bool { abs(getiri ?? 0) <= (sans ?? 0) }

    var positions: [KarnePosition] { (poz ?? []).sorted { ($0.tutar ?? 0) > ($1.tutar ?? 0) } }
}

struct KarneRef: Decodable, Identifiable {
    let id: String
    let ad: String
    let birim: String
    let getiri: Double?
    let egri: [KarnePoint]?
}
