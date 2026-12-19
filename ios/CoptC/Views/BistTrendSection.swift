import SwiftUI

/// BIST sekmesi · Trend-20 — sinyaller (AL / SAT / TUT) ve 100.000 TL kağıt portföy.
struct BistTrendSection: View {
    let feed: BistPaperFeed?
    let error: String?

    private let profit = Color(red: 0.20, green: 0.90, blue: 0.55)

    private var sig: BistTrendSignals? { feed?.signals }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let error, !error.isEmpty {
                Text(error).font(.footnote).foregroundStyle(Theme.red)
            }
            if feed == nil && (error ?? "").isEmpty {
                SoftCard {
                    Text("Trend-20 yükleniyor…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mut)
                }
            }
            if let feed {
                portfolioCard(feed)
                regimeCard
                signalSection("AL · sonraki açılışta", rows: sig?.al ?? [], color: profit, empty: "Yeni AL sinyali yok")
                signalSection("SAT · sonraki açılışta", rows: sig?.sat ?? [], color: Theme.red, empty: "SAT sinyali yok")
                positionsSection(feed.positions ?? [])
                pendingSection(feed.pending ?? [])
                tradesSection(feed)
                if let rules = sig?.rules {
                    Text(rules)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.mut)
                }
            }
        }
    }

    // MARK: kartlar

    private func portfolioCard(_ f: BistPaperFeed) -> some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Kağıt portföy")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.mut)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(tl(f.equity))
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    Text(pct(f.pnlPct))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.pnlColor(f.pnlPct))
                }
                HStack {
                    stat("Nakit", tl(f.cash))
                    stat("K/Z", tl(f.pnl), color: Theme.pnlColor(f.pnl))
                    stat("Doluluk", sig?.slots ?? "\((f.positions ?? []).count)/20")
                }
                HStack {
                    stat("Başlangıç", tl(f.startCash))
                    stat("Kapanan", "\(f.closed ?? 0)")
                    stat("Kazanma", f.winRate.map { String(format: "%%%.0f", $0) } ?? "—")
                }
            }
        }
    }

    private var regimeCard: some View {
        let on = sig?.xu100On == true
        return SoftCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("XU100 trend")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.mut)
                    Spacer()
                    Text(on ? "AÇIK" : "KAPALI")
                        .font(.system(size: 11, weight: .heavy))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(on ? profit : Theme.red)
                        .background((on ? profit : Theme.red).opacity(0.14))
                        .clipShape(Capsule())
                }
                Text("XU100 \(num(sig?.xu100)) · SMA100 \(num(sig?.xu100Sma100))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(on ? "Yeni girişlere izin var" : "Endeks SMA100 altında — yeni giriş yok, mevcutlar kurala göre tutulur")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.mut)
                Text("Sinyal günü \(sig?.barDate ?? "—")")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.mut)
            }
        }
    }

    private func signalSection(_ title: String, rows: [BistTrendRow], color: Color, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(title)
            if rows.isEmpty {
                Text(empty).font(.footnote).foregroundStyle(Theme.mut)
            } else {
                ForEach(rows) { r in
                    HStack {
                        Text(r.symbol)
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(color)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(num(r.close)) TL")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.ink)
                            Text("SMA100 \(num(r.sma100)) · 6 ay \(pct(r.mom6m))")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.mut)
                        }
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private func positionsSection(_ rows: [BistPaperPosition]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Açık pozisyonlar (\(rows.count))")
            if rows.isEmpty {
                Text("Açık pozisyon yok").font(.footnote).foregroundStyle(Theme.mut)
            } else {
                ForEach(rows) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(p.symbol)
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Text(pct(p.pnlPct))
                                .font(.system(size: 14, weight: .heavy))
                                .foregroundStyle(Theme.pnlColor(p.pnlPct))
                        }
                        Text("\(p.qty ?? 0) lot · giriş \(num(p.entryPrice)) (\(p.entryDate ?? "—")) · son \(num(p.last))")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.mut)
                        Text("Değer \(tl(p.value)) · K/Z \(tl(p.pnl))")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.mut)
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private func pendingSection(_ rows: [BistPaperOrder]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Bekleyen emirler")
            if rows.isEmpty {
                Text("Bekleyen emir yok").font(.footnote).foregroundStyle(Theme.mut)
            } else {
                ForEach(rows) { o in
                    HStack {
                        Text(o.side)
                            .font(.system(size: 10, weight: .heavy))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .foregroundStyle(o.side == "AL" ? profit : Theme.red)
                            .background((o.side == "AL" ? profit : Theme.red).opacity(0.14))
                            .clipShape(Capsule())
                        Text(o.symbol)
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("açılışta · 10:15")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.mut)
                    }
                }
            }
        }
    }

    private func tradesSection(_ f: BistPaperFeed) -> some View {
        let rows = f.trades ?? []
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Kapanan işlemler")
            if rows.isEmpty {
                Text("Henüz kapanan işlem yok").font(.footnote).foregroundStyle(Theme.mut)
            } else {
                ForEach(rows.prefix(40)) { t in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(t.symbol)
                                .font(.system(size: 14, weight: .heavy))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Text("\(pct(t.pnlPct)) · \(tl(t.pnl))")
                                .font(.system(size: 13, weight: .heavy))
                                .foregroundStyle(Theme.pnlColor(t.pnl))
                        }
                        Text("\(t.entryDate ?? "—") \(num(t.entryPrice)) → \(t.exitDate ?? "—") \(num(t.exitPrice)) · \(t.qty ?? 0) lot")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.mut)
                    }
                    .padding(12)
                    .background(Theme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    // MARK: yardımcılar

    private func sectionTitle(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.mut)
            .padding(.top, 4)
    }

    private func stat(_ k: String, _ v: String, color: Color = Theme.ink) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.mut)
            Text(v)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func num(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%.2f", v)
    }

    private func pct(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%@%.2f%%", v >= 0 ? "+" : "", v)
    }

    private func tl(_ v: Double?) -> String {
        guard let v else { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "tr_TR")
        f.maximumFractionDigits = 0
        return (f.string(from: NSNumber(value: v)) ?? String(format: "%.0f", v)) + " TL"
    }
}
