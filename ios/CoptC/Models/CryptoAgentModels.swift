import Foundation

/// /api/mobile/crypto-agent — Kripto Ajan: kaldıraçlı (Trend-50) + kaldıraçsız (Kripto Trend) kağıt hesaplar.
struct CryptoAgentFeed: Decodable {
    let ok: Bool?
    let error: String?
    let kaldirac: LevAccount?
    let spot: SpotAccount?
    let sepet: SepetAccount?
}

struct LevAccount: Decodable {
    let ok: Bool?
    let error: String?
    let algo: String?
    let baslangic: String?
    let baslangicKasa: Double?
    let kasa: Double?
    let acikKar: Double?
    let ozkaynak: Double?
    let pnl: Double?
    let pnlPct: Double?
    let zirve: Double?
    let durdur: Bool?
    let teminat: Double?
    let kaldirac: Double?
    let kullanilanTeminat: Double?
    let acik: [LevTrade]?
    let kapanan: [LevTrade]?
    let kapananN: Int?
    let isabet: Double?
    let coins: [String: LevCoin]?
    let fiyatlar: [String: Double]?
    let gunlukAt: String?
    let fiyatAt: String?
    let kurallar: String?
    let durum: AgentStatus?
    let coinList: [String]?
    let maxPoz: Int?
    let teminatMax: Double?

    enum CodingKeys: String, CodingKey {
        case coinList = "coin_list"
        case maxPoz = "max_poz"
        case teminatMax = "teminat_max"
        case ok, error, algo, baslangic, kasa, durum, pnl, zirve, durdur, teminat, kaldirac, acik, kapanan, isabet, coins, fiyatlar, kurallar
        case baslangicKasa = "baslangic_kasa"
        case acikKar = "acik_kar"
        case ozkaynak
        case pnlPct = "pnl_pct"
        case kullanilanTeminat = "kullanilan_teminat"
        case kapananN = "kapanan_n"
        case gunlukAt = "gunluk_at"
        case fiyatAt = "fiyat_at"
    }
}

struct LevTrade: Decodable, Identifiable {
    let coin: String
    let giris: String?
    let cikis: String?
    let yon: String?
    let girisFiyat: Double?
    let cikisFiyat: Double?
    let stop: Double?
    let pnl: Double?
    let neden: String?
    let acik: Bool?
    let sonFiyat: Double?
    let canliPnl: Double?

    var id: String { coin + (giris ?? "") + (yon ?? "") }
    var isLong: Bool { yon == "LONG" }
    var shownPnl: Double? { acik == true ? (canliPnl ?? pnl) : pnl }

    enum CodingKeys: String, CodingKey {
        case coin, giris, cikis, yon, stop, pnl, neden, acik
        case girisFiyat = "giris_fiyat"
        case cikisFiyat = "cikis_fiyat"
        case sonFiyat = "son_fiyat"
        case canliPnl = "canli_pnl"
    }
}

struct LevCoin: Decodable {
    let kapanis: Double?
    let sma50: Double?
    let trend: String?
    let bar: String?
}

struct SpotAccount: Decodable {
    let ok: Bool?
    let error: String?
    let algo: String?
    let baslangicKasa: Double?
    let deger: Double?
    let nakit: Double?
    let yatirim: Double?
    let dolulukPct: Double?
    let pnl: Double?
    let pnlPct: Double?
    let poz: [SpotPosition]?
    let defter: [SpotTx]?
    let satisN: Int?
    let isabet: Double?
    let cekirdek: [String: SpotCore]?
    let btcIzin: Bool?
    let btcSma100: Double?
    let sonBar: String?
    let gunlukAt: String?
    let fiyatAt: String?
    let kurallar: String?
    let durum: AgentStatus?

    enum CodingKeys: String, CodingKey {
        case ok, error, algo, deger, durum, nakit, yatirim, pnl, poz, defter, isabet, cekirdek, kurallar
        case baslangicKasa = "baslangic_kasa"
        case dolulukPct = "doluluk_pct"
        case pnlPct = "pnl_pct"
        case satisN = "satis_n"
        case btcIzin = "btc_izin"
        case btcSma100 = "btc_sma100"
        case sonBar = "son_bar"
        case gunlukAt = "gunluk_at"
        case fiyatAt = "fiyat_at"
    }
}

struct SpotPosition: Decodable, Identifiable {
    let coin: String
    let adet: Double?
    let giris: Double?
    let tarih: String?
    let sonFiyat: Double?
    let deger: Double?
    let karPct: Double?

    var id: String { coin }

    enum CodingKeys: String, CodingKey {
        case coin, adet, giris, tarih, deger
        case sonFiyat = "son_fiyat"
        case karPct = "kar_pct"
    }
}

struct SpotTx: Decodable, Identifiable {
    let tarih: String?
    let islem: String?
    let coin: String
    let fiyat: Double?
    let usdt: Double?
    let karPct: Double?

    var id: String { (tarih ?? "") + (islem ?? "") + coin }

    enum CodingKeys: String, CodingKey {
        case tarih, islem, coin, fiyat, usdt
        case karPct = "kar_%"
    }
}

struct SpotCore: Decodable {
    let kapanis: Double?
    let sma50: Double?
    let durum: String?
}

/// Sunucudaki "Durum" kartı: neden bekliyor / hangi seviyede sinyal gelir.
/// Metinler sunucuda kurala bağlı üretilir; kural değişince uygulama güncellemesi gerekmez.
struct AgentStatus: Decodable {
    let ozet: String?
    let kontrol: String?
    let satirlar: [AgentStatusRow]?
}

struct AgentStatusRow: Decodable, Identifiable {
    let coin: String
    let durum: String?
    let metin: String?
    let uzaklikPct: Double?

    var id: String { coin }

    enum CodingKeys: String, CodingKey {
        case coin, durum, metin
        case uzaklikPct = "uzaklik_pct"
    }
}

/// Kripto Trend Sepeti: en likit 20 coinde long/short trend, kağıt hesap (sunucu: kripto_sepet/view.py).
struct SepetAccount: Decodable {
    let ok: Bool?
    let error: String?
    let algo: String?
    let baslangic: String?
    let baslangicKasa: Double?
    let kasa: Double?
    let ozkaynak: Double?
    let zirve: Double?
    let durdur: Bool?
    let sonBar: String?
    let poz: [SepetPosition]?
    let defter: [SepetTx]?
    let kurallar: String?

    enum CodingKeys: String, CodingKey {
        case ok, error, algo, baslangic, kasa, ozkaynak, zirve, durdur, poz, defter, kurallar
        case baslangicKasa = "baslangic_kasa"
        case sonBar = "son_bar"
    }
}

struct SepetPosition: Decodable, Identifiable {
    let coin: String
    let yon: String?
    let adet: Double?
    let giris: Double?
    let sonFiyat: Double?
    let tarih: String?

    var id: String { coin }
    var isLong: Bool { yon == "LONG" }

    enum CodingKeys: String, CodingKey {
        case coin, yon, adet, giris, tarih
        case sonFiyat = "son_fiyat"
    }
}

struct SepetTx: Decodable, Identifiable {
    let id: Int
    let tarih: String?
    let coin: String
    let yon: String?
    let usdt: Double?
    let fiyat: Double?
    let kar: Double?
}
