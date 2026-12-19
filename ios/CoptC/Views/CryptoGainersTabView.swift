import SwiftUI

struct CryptoGainersTabView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var stream = PriceStream.shared
    @State private var query = ""

    private var feed: CryptoGainerFeed? { appState.cryptoGainerFeed }
    private var down: Bool { appState.cryptoGainerSide == .down }
    private var rows: [GainerRow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let base = feed?.rows ?? []
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.base.uppercased().contains(q) || $0.symbol.uppercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "Kripto", accent: appState.cryptoGainerSide.title,
                                 subtitle: subtitleLine, icon: "bitcoinsign",
                                 loading: appState.isLoading)
                    LiveDot()
                    PillTabs(items: CryptoGainerSide.allCases, selection: $appState.cryptoGainerSide, title: { $0.title })
                        .onChange(of: appState.cryptoGainerSide) { _ in
                            Task { await appState.refreshCryptoGainers() }
                        }
                    SearchShell {
                        TextField("Coin ara…", text: $query)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .foregroundStyle(DS.ink)
                    }
                    if let err = appState.cryptoGainerError {
                        Text(err).font(.footnote).foregroundStyle(DS.red)
                    }
                    if let top = rows.first {
                        hero(top)
                        barsCard
                    }
                    scalpAlerts
                    SectionLabel(text: down ? "Düşenler listesi" : "Yükselenler listesi", trailing: "\(rows.count) coin")
                    if rows.isEmpty {
                        RowCard {
                            Text(appState.isLoading ? "Liste yükleniyor…" : "Kayıt yok")
                                .font(.footnote)
                                .foregroundStyle(DS.mut)
                        }
                    } else {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                            CryptoGainerCard(row: row, rank: idx + 1, down: down, live: stream.live(symbol: row.symbol))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await appState.refreshCryptoGainers() }
            .task(id: subsKey) {
                PriceStream.shared.use(owner: "gainers", bases: subsKey.split(separator: ",").map(String.init))
            }
            .onDisappear { PriceStream.shared.release(owner: "gainers") }
            .task {
                await appState.refreshCryptoGainers(silent: true)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    if Task.isCancelled { break }
                    await appState.refreshCryptoGainers(silent: true)
                }
            }
        }
    }

    /// Akışa abone olunacak coinler (liste + scalp uyarıları).
    private var subsKey: String {
        let a = (feed?.rows ?? []).prefix(80).map { PriceStream.base(of: $0.symbol).0 }
        let b = (feed?.alerts ?? []).map { PriceStream.base(of: $0.symbol).0 }
        return Array(Set(a + b)).sorted().joined(separator: ",")
    }

    private func liveChg(_ r: GainerRow) -> Double? {
        guard let live = stream.live(symbol: r.symbol), let p = r.price, p > 0, let c = r.chg else { return r.chg }
        let open = p / (1 + c / 100)
        return (live / open - 1) * 100
    }

    private var subtitleLine: String {
        var bits: [String] = [feed?.note ?? "Binance USDT-M perpetual · son 24 saat"]
        if let u = feed?.updated, !u.isEmpty { bits.append(u) }
        return bits.joined(separator: " · ")
    }

    private func hero(_ r: GainerRow) -> some View {
        GlowCard(glow: down ? DS.red : DS.lime, glow2: down ? DS.purple : DS.green) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    SymbolAvatar(text: r.base, size: 46, tint: down ? DS.red : DS.lime)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(down ? "Günün en çok düşeni" : "Günün lideri")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.mut)
                        Text(r.base)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.ink)
                    }
                    Spacer()
                    SignalPill(text: "#1", color: down ? DS.red : DS.lime, filled: true)
                }
                BigNumber(value: CryptoFmt.chg(liveChg(r), down: down), size: 52, color: down ? DS.red : DS.ink)
                HStack(spacing: 10) {
                    stat("Fiyat", CryptoFmt.price(stream.live(symbol: r.symbol) ?? r.price))
                    stat("24s hacim", CryptoFmt.volume(r.qv))
                }
            }
        }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k).font(.system(size: 10, weight: .medium)).foregroundStyle(DS.mut)
            Text(v).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
    }

    private var barsCard: some View {
        GlowCard(glow: DS.green, glow2: DS.purple) {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(icon: "chart.bar.fill", title: "İlk 7 · 24 saat", trailing: "%")
                GradientBars(bars: rows.prefix(7).map { .init(id: $0.id, label: $0.base, value: $0.chg ?? 0) }, height: 150)
            }
        }
    }

    private var scalpAlerts: some View {
        let alerts = feed?.alerts ?? []
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Scalp uyarıları", trailing: "1 dk · \(feed?.scalpUpdated ?? "—")")
            if alerts.isEmpty {
                RowCard {
                    Text("Yeni AL/SAT sinyali yok")
                        .font(.footnote)
                        .foregroundStyle(DS.mut)
                }
            } else {
                ForEach(Array(alerts.prefix(6))) { alert in
                    CryptoScalpAlertRow(alert: alert, live: stream.live(symbol: alert.symbol))
                }
            }
        }
    }
}

enum CryptoFmt {
    static func chg(_ v: Double?, down: Bool) -> String {
        guard let v else { return "—" }
        return down ? String(format: "%.2f%%", v) : String(format: "+%.2f%%", v)
    }

    static func price(_ v: Double?) -> String {
        guard let v else { return "—" }
        if v >= 1000 { return String(format: "%.1f", v) }
        if v >= 1 { return String(format: "%.4f", v) }
        return String(format: "%.6f", v)
    }

    static func volume(_ qv: Double?) -> String {
        guard let qv else { return "—" }
        if qv >= 1_000_000_000 { return String(format: "%.2fB", qv / 1_000_000_000) }
        if qv >= 1_000_000 { return String(format: "%.1fM", qv / 1_000_000) }
        if qv >= 1_000 { return String(format: "%.0fK", qv / 1_000) }
        return String(format: "%.0f", qv)
    }
}

struct CryptoGainerCard: View {
    let row: GainerRow
    let rank: Int
    let down: Bool
    var live: Double? = nil

    private var price: Double? { live ?? row.price }
    private var chg: Double? {
        guard let live, let p = row.price, p > 0, let c = row.chg else { return row.chg }
        return (live / (p / (1 + c / 100)) - 1) * 100
    }

    var body: some View {
        RowCard {
            HStack(spacing: 12) {
                SymbolAvatar(text: row.base, size: 42, tint: down ? DS.red : DS.lime)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.base)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.ink)
                    Text("#\(rank) · \(CryptoFmt.price(price)) · hacim \(CryptoFmt.volume(row.qv))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                        .lineLimit(1)
                }
                Spacer()
                Text(CryptoFmt.chg(chg, down: (chg ?? 0) < 0))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle((chg ?? 0) < 0 ? DS.red : DS.lime)
                    .contentTransition(.numericText())
            }
        }
    }
}

struct CryptoScalpAlertRow: View {
    let alert: CryptoScalpAlert
    var live: Double? = nil

    private func dist(_ target: Double?) -> String {
        guard let live, live > 0, let target else { return "—" }
        return String(format: "%%%.2f", abs(target / live - 1) * 100)
    }

    var body: some View {
        let tint = alert.isLong ? DS.lime : DS.red
        RowCard {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(systemName: alert.isLong ? "arrow.up.right" : "arrow.down.right", size: 40, tint: tint, ring: tint.opacity(0.5))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(alert.base)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        SignalPill(text: alert.isLong ? "AL" : "SAT", color: tint)
                        Text("\(alert.quality ?? 0)/100")
                            .font(.system(size: 10))
                            .foregroundStyle(DS.mut)
                    }
                    Text("TP \(CryptoFmt.price(alert.tp)) · SL \(CryptoFmt.price(alert.sl))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                    if let live {
                        Text("Anlık \(CryptoFmt.price(live)) · TP'ye \(dist(alert.tp)) · SL'ye \(dist(alert.sl))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DS.lime)
                    }
                    if let g = alert.guidance, !g.isEmpty {
                        Text(g)
                            .font(.system(size: 10))
                            .foregroundStyle(DS.mut)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
