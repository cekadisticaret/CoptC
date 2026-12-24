import SwiftUI

/// İki kağıt portföyün kısa karşılaştırması. Defterler ortak başladığı için % ikisinde de
/// aynı başlangıç kasasına (200.000 TL) göredir.
struct BistCompareCard: View {
    let main: BistPaperFeed
    let stop20: BistPaperFeed?

    var body: some View {
        GlowCard(glow: DS.lime, glow2: DS.purple) {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(icon: "arrow.left.arrow.right", title: "Karşılaştırma",
                          trailing: main.started.map { "başlangıç " + BistFmt.day($0) })
                HStack(alignment: .top, spacing: 10) {
                    column("Trend-20", main)
                    column("+ %20 stop", stop20)
                }
                Text(footnote)
                    .font(.system(size: 12))
                    .foregroundStyle(DS.mut)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footnote: String {
        guard let s = stop20 else { return "İkinci portföy yükleniyor…" }
        if s.isWaiting { return "İkinci portföy \(s.message ?? "henüz başlamadı"). Trend-20'yi kopyalayarak başlar." }
        guard let a = main.equity, let b = s.equity else { return "—" }
        let d = b - a
        if abs(d) < 1 { return "İki portföy şu an eşit." }
        return "\(d > 0 ? "%20 stoplu" : "Trend-20") \(DS.num(abs(d), digits: 0)) TL önde."
    }

    private func column(_ title: String, _ f: BistPaperFeed?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.mut)
            Text(f?.equity.map { DS.num($0, digits: 0) + " TL" } ?? "—")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(DS.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(f?.equity == nil ? "henüz başlamadı" : DS.pct(f?.pnlPct))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(BistFmt.gain(f?.pnl))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
    }
}

/// İkinci kağıt portföy: toplam, K/Z, nakit ve stop seviyeli açık pozisyonlar.
struct BistStop20Card: View {
    let feed: BistPaperFeed?
    let error: String?

    var body: some View {
        GlowCard(glow: DS.purple, glow2: DS.lime) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: "shield.lefthalf.filled", size: 44, tint: DS.lime, ring: DS.lime.opacity(0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Trend-20 + %20 stop")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        Text("İkinci kağıt portföy · zirve kapanıştan %20 düşünce satar. Hisse alışın %15 üstünde kapanınca satış seviyesi en az alış fiyatına (komisyon dahil) çıkar.")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.mut)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let feed {
                    if feed.isWaiting { waiting(feed) } else { active(feed) }
                } else {
                    Text((error ?? "").isEmpty ? "Yükleniyor…" : "Şu an alınamadı: \(error ?? "")")
                        .font(.footnote)
                        .foregroundStyle(DS.mut)
                }
            }
        }
    }

    private func waiting(_ f: BistPaperFeed) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(f.message ?? "Henüz başlamadı")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(DS.ink)
            Text("O an Trend-20'nin kasasını ve açık pozisyonlarını kopyalar, sonra kendi başına ilerler.")
                .font(.system(size: 12))
                .foregroundStyle(DS.mut)
        }
    }

    @ViewBuilder
    private func active(_ f: BistPaperFeed) -> some View {
        Text("Toplam değer")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(DS.mut)
        BigNumber(value: DS.num(f.equity), unit: "TL", size: 36)
        row("Başlangıçtan beri", "\(BistFmt.tl(f.pnl)) · \(DS.pct(f.pnlPct))", BistFmt.gain(f.pnl))
        row("Nakit", "\(DS.num(f.cash, digits: 0)) TL", DS.ink)
        row("Doluluk", "\((f.positions ?? []).count)/\(f.maxSlots ?? 10)", DS.ink)
        if (f.positions ?? []).isEmpty {
            Text("Açık pozisyon yok").font(.footnote).foregroundStyle(DS.mut)
        }
        ForEach(f.positions ?? []) { p in position(p) }
    }

    private func position(_ p: BistPaperPosition) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SymbolAvatar(text: p.symbol, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.symbol)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.ink)
                    Text("\(DS.num(Double(p.qty ?? 0), digits: 0)) lot · \(BistFmt.day(p.entryDate))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(BistFmt.tl(p.profit))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text(DS.pct(p.pnlPct))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(BistFmt.gain(p.profit))
                .lineLimit(1)
            }
            row("Alış", "\(DS.num(p.entryPrice)) TL", DS.ink)
            row(p.live == true ? "Güncel" : "Son kayıtlı", "\(DS.num(p.price)) TL", DS.ink)
            row("Zirve kapanış", "\(DS.num(p.peakClose)) TL", DS.ink)
            row("Satış seviyesi", "\(DS.num(p.stopLevel)) TL", Color.orange)
            if let protection = protection(p) { row("Alış koruması", protection, DS.ink) }
            row("SMA100", "\(DS.num(p.sma100)) TL", DS.ink)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
        .accessibilityElement(children: .combine)
    }

    private func protection(_ p: BistPaperPosition) -> String? {
        if p.breakevenArmed == true {
            return p.breakevenLevel.map { "açık · en az \(DS.num($0)) TL" } ?? "açık"
        }
        return p.breakevenArmsAt.map { "\(DS.num($0)) TL kapanışta açılır" }
    }

    private func row(_ k: String, _ v: String, _ color: Color) -> some View {
        HStack {
            Text(k).foregroundStyle(DS.mut)
            Spacer(minLength: 8)
            Text(v)
                .fontWeight(.semibold)
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
        }
        .font(.system(size: 13))
    }
}

private enum BistFmt {
    static func gain(_ v: Double?) -> Color {
        guard let v, v != 0 else { return DS.mut }
        return v > 0 ? DS.green : DS.red
    }

    static func tl(_ v: Double?) -> String {
        guard let v else { return "—" }
        return (v > 0 ? "+" : "") + DS.num(v) + " TL"
    }

    /// "2026-12-21" → "21.12.2026"
    static func day(_ iso: String?) -> String {
        guard let iso, iso.count >= 10 else { return "—" }
        return iso.prefix(10).split(separator: "-").reversed().joined(separator: ".")
    }
}
