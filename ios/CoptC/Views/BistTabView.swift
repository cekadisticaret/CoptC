import SwiftUI

/// agent: Trend-20 kağıt portföy (BIST Ajan) · scan: Yükselecek / Düşecek / Yakın.
struct BistTabView: View {
    enum Mode { case agent, scan }
    var mode: Mode = .scan

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var stream = PriceStream.shared
    @State private var query = ""

    private static let scanSides: [BistSide] = [.up, .down, .wait]

    private var feed: BistFeed? { appState.bistFeed }
    private var rows: [BistRow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = feed?.rows ?? []
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.symbol.uppercased().contains(q) || $0.name.uppercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    if mode == .agent {
                        ScreenHeader(lead: "BIST", accent: "Ajan",
                                     subtitle: "Trend-20 · en likit 60 hisse · günlük kapanış · kağıt portföy",
                                     icon: "cpu", loading: appState.isLoading)
                        let main = appState.bistPaper?.applying(stream.bist)
                        let stop20 = appState.bistStop20?.applying(stream.bist)
                        if let main { BistCompareCard(main: main, stop20: stop20) }
                        BistTrendSection(feed: main, error: appState.bistPaperError, streaming: stream.connected,
                                         afterPositions: AnyView(BistStop20Card(feed: stop20, error: appState.bistStop20Error)))
                    } else {
                        ScreenHeader(lead: "BIST", accent: appState.bistSide.title,
                                     subtitle: subtitleLine, icon: "chart.line.uptrend.xyaxis",
                                     loading: appState.isLoading)
                        sidePicker
                        scanContent
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await reload(silent: false) }
            .task(id: subsKey) {
                guard mode == .agent else { return }
                PriceStream.shared.use(owner: "bist", bases: subsKey.split(separator: ",").map(String.init))
            }
            .onDisappear { if mode == .agent { PriceStream.shared.release(owner: "bist") } }
            .task {
                if mode == .scan && appState.bistSide == .trend { appState.bistSide = .up }
                await reload(silent: true)
                while !Task.isCancelled {
                    let warming = mode == .scan && appState.bistFeed?.isWarming == true
                    let sec: UInt64 = warming ? 8 : (mode == .agent ? 60 : 120)
                    try? await Task.sleep(nanoseconds: sec * 1_000_000_000)
                    if Task.isCancelled { break }
                    await reload(silent: true)
                }
            }
        }
    }

    /// Socket'ten istenecek açık pozisyonlar ("BIST:ENERY,…").
    private var subsKey: String {
        guard mode == .agent else { return "" }
        let rows = (appState.bistPaper?.positions ?? []) + (appState.bistStop20?.positions ?? [])
        return Set(rows.map { "BIST:" + $0.symbol }).sorted().joined(separator: ",")
    }

    private func reload(silent: Bool) async {
        if mode == .agent {
            async let second: Void = appState.refreshBistStop20()
            await appState.refreshBistPaper(silent: silent)
            await second
        } else {
            if appState.bistSide == .trend { appState.bistSide = .up }
            await appState.refreshBist(silent: silent)
        }
    }

    @ViewBuilder
    private var scanContent: some View {
        searchBar
        if let err = appState.bistError {
            Text(err).font(.footnote).foregroundStyle(DS.red)
        }
        if rows.isEmpty {
            GlowCard {
                HStack(spacing: 12) {
                    IconBadge(systemName: feed?.isWarming == true ? "hourglass" : "moon.zzz", size: 40)
                    Text(emptyText)
                        .font(.subheadline)
                        .foregroundStyle(DS.mut)
                }
            }
        } else {
            scanSummary
            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                BistCard(row: row, rank: idx + 1)
            }
        }
        if appState.bistSide == .up {
            BistHistorySection(hours: 3, block: feed?.history?.h3)
            BistHistorySection(hours: 5, block: feed?.history?.h5)
            BistHistorySection(hours: 10, block: feed?.history?.h10)
        }
    }

    /// Üst özet: sinyal sayısı + 1 saatlik değişim çubukları.
    private var scanSummary: some View {
        GlowCard(glow: DS.lime, glow2: DS.purple) {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(icon: appState.bistSide == .up ? "arrow.up.right" : appState.bistSide == .down ? "arrow.down.right" : "scope",
                          title: appState.bistSide == .up ? "Yükselme sinyalleri" : appState.bistSide == .down ? "Düşüş sinyalleri" : "Kesişime yakın",
                          trailing: feed?.session == true ? "seans açık" : "seans kapalı")
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(value: "\(rows.count)", unit: "hisse", size: 48)
                    Spacer()
                    Text("1 saatlik mum")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
                GradientBars(bars: rows.prefix(7).map { .init(id: $0.id, label: $0.symbol, value: $0.chg1h ?? $0.chg ?? 0) }, height: 140)
            }
        }
    }

    private var subtitleLine: String {
        if appState.bistSide == .trend {
            return "Trend-20 · en likit 60 hisse · günlük kapanış · kağıt portföy"
        }
        var bits: [String] = [feed?.subtitle ?? "BIST 100 · 1 saat · EMA5/13 + RSI5"]
        if feed?.session == true { bits.append("seans açık") }
        else if feed?.session == false { bits.append("seans kapalı") }
        if let u = feed?.updated, !u.isEmpty { bits.append(u) }
        return bits.joined(separator: " · ")
    }

    private var sidePicker: some View {
        PillTabs(items: Self.scanSides, selection: $appState.bistSide, title: { $0.title })
            .onChange(of: appState.bistSide) { side in
                if side != .trend { Task { await appState.refreshBist() } }
            }
    }

    private var searchBar: some View {
        SearchShell {
            TextField("Hisse ara…", text: $query)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .foregroundStyle(DS.ink)
        }
    }

    private var emptyText: String {
        if feed?.isWarming == true {
            return feed?.subtitle ?? "BIST 100 taranıyor — birkaç saniye içinde yenilenecek"
        }
        if feed?.session == false {
            return "Seans kapalı — BIST 09:50'de açılır. Geçmiş sinyaller altta."
        }
        switch appState.bistSide {
        case .wait: return "Yakın aday yok"
        case .down: return "Bu saatte düşüş sinyali yok"
        default: return "Bu saatte yükselme sinyali yok — Yakın sekmesine bak"
        }
    }
}

/// Bütün kayıtlar, en yeni üstte; başta gerçek ortalama.
struct BistHistorySection: View {
    let hours: Int
    let block: BistHistoryBlock?
    @State private var showAll = false

    private var rows: [BistHistRow] { block?.rows ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Geçmiş · \(hours) saat", trailing: rows.isEmpty ? nil : "\(rows.count) kayıt")
            if rows.isEmpty {
                RowCard {
                    Text("Henüz kayıtlı AL sinyali yok")
                        .font(.footnote)
                        .foregroundStyle(DS.mut)
                }
            } else {
                if let avg = block?.avgPct, let n = block?.done, n > 0 {
                    summary(avg: avg, n: n)
                }
                ForEach(showAll ? rows : Array(rows.prefix(12))) { row in
                    BistHistCard(row: row, hoursLabel: "\(hours)s")
                }
                if rows.count > 12 {
                    Button(showAll ? "Daha az göster" : "Tümünü göster (\(rows.count))") { showAll.toggle() }
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.lime)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(.top, 6)
    }

    private func summary(avg: Double, n: Int) -> some View {
        RowCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ortalama sonuç")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.ink)
                    Text("Sonucu belli \(n) kayıt\(block?.winPct.map { " · kazanan %\($0)" } ?? "") · komisyon hariç")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
                Spacer(minLength: 4)
                Text("\(avg >= 0 ? "+" : "")\(String(format: "%.2f", avg))%")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(DS.pnl(avg))
            }
        }
    }
}

struct BistCard: View {
    let row: BistRow
    let rank: Int

    var body: some View {
        let tint = row.isLong ? DS.lime : DS.red
        GlowCard(glow: row.isLong ? DS.green : DS.red, glow2: DS.purple, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    SymbolAvatar(text: row.symbol, size: 46, tint: tint)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(row.symbol)
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(DS.ink)
                            SignalPill(text: (row.signal ?? "BEKLE").uppercased(), color: tint)
                        }
                        Text(row.name)
                            .font(.system(size: 11))
                            .foregroundStyle(DS.mut)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text("#\(rank)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.mut)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    BigNumber(value: DS.num(row.price), unit: "TL", size: 34)
                    Text(DS.pct(row.chg))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DS.pnl(row.chg))
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Kalite")
                        Spacer()
                        Text("\(row.quality ?? 0)/100")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(DS.mut)
                    GradientMeter(progress: Double(row.quality ?? 0) / 100)
                }
                HStack(spacing: 8) {
                    mini("1s", DS.pct(row.chg1h), color: DS.pnl(row.chg1h))
                    mini("RSI", row.rsi.map { String(format: "%.1f", $0) } ?? "—")
                    mini("EMA fark", row.emaGap.map { String(format: "%.3f%%", $0) } ?? "—")
                }
                HStack(spacing: 8) {
                    mini("Hedef (TP)", DS.num(row.tp), color: DS.lime)
                    mini("Stop (SL)", DS.num(row.sl), color: DS.red)
                }
                if let g = row.guidance, !g.isEmpty {
                    Text(g)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                        .lineLimit(3)
                }
            }
        }
    }

    private func mini(_ k: String, _ v: String, color: Color = DS.ink) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.mut)
            Text(v)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.35)))
    }
}

struct BistHistCard: View {
    let row: BistHistRow
    let hoursLabel: String

    var body: some View {
        RowCard {
            HStack(spacing: 12) {
                SymbolAvatar(text: row.symbol, size: 40, tint: row.isDone ? DS.pnl(row.pnlPct) : DS.mut)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.symbol)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        SignalPill(text: (row.signal ?? "AL").uppercased(), color: DS.lime)
                        Text("\(row.quality ?? 0)/100")
                            .font(.system(size: 10))
                            .foregroundStyle(DS.mut)
                    }
                    Text("Sinyal \(row.signalTr ?? "—") · \(px(row.signalPrice)) TL")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                    Text("\(row.isDone ? "\(hoursLabel) sonra" : "Kontrol") · \(row.dueTr ?? row.checkTr ?? "—") · \(px(row.checkPrice)) TL\(crossNote)")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Text(pnlText)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(row.isDone ? DS.pnl(row.pnlPct) : Color.orange)
            }
        }
    }

    private var pnlText: String {
        if row.status == "skipped" { return "veri yok" }
        if !row.isDone { return "bekliyor" }
        let p = row.pnlPct ?? 0
        return String(format: "%@%.2f%%", p >= 0 ? "+" : "", p)
    }

    private var crossNote: String {
        guard row.crossDay == true, let tot = row.pnlTotalPct else { return "" }
        return " · kontrol günü · toplam \(tot >= 0 ? "+" : "")\(String(format: "%.2f", tot))%"
    }

    private func px(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%.2f", v)
    }
}
