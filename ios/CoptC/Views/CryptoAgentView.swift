import SwiftUI

enum CryptoAgentSide: String, CaseIterable, Hashable {
    case lev, spot, sepet
    var title: String {
        switch self {
        case .lev: return "Kaldıraçlı"
        case .spot: return "Kaldıraçsız"
        case .sepet: return "Sepet"
        }
    }
}

/// Kripto Ajan — üç kağıt hesap: Kaldıraç Trend-50 (200 USDT × 10x), Kripto Trend (kaldıraçsız) ve Trend Sepeti (20 coin, iki yönlü).
struct CryptoAgentView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var stream = PriceStream.shared
    @State private var side: CryptoAgentSide = .lev

    private var subsKey: String {
        let spot = (appState.cryptoAgent?.spot?.poz ?? []).map(\.coin)
        let lev = appState.cryptoAgent?.kaldirac?.coinList ?? ["BTC", "ETH"]
        let sepet = (appState.cryptoAgent?.sepet?.poz ?? []).map(\.coin).filter { !$0.hasPrefix("1000") }
        return Array(Set(lev + spot + sepet)).sorted().joined(separator: ",")
    }

    private var subtitle: String {
        let f = appState.cryptoAgent
        switch side {
        case .lev: return "\(f?.kaldirac?.algo ?? "Kaldıraçlı") · \((f?.kaldirac?.coinList ?? []).joined(separator: "/")) · 200 USDT × 10x · 03:00"
        case .spot: return "\(f?.spot?.algo ?? "Kaldıraçsız") · BTC/ETH/SOL hariç · günlük kapanış 03:00"
        case .sepet: return "\(f?.sepet?.algo ?? "Trend Sepeti") · en likit 20 coin · her gün 03:06"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "Kripto", accent: "Ajan",
                                 subtitle: subtitle,
                                 icon: "sparkles", loading: appState.isLoading)
                    PillTabs(items: CryptoAgentSide.allCases, selection: $side, title: { $0.title })
                    LiveDot()
                    if let err = appState.cryptoAgentError {
                        Text(err).font(.footnote).foregroundStyle(DS.red)
                    }
                    if appState.cryptoAgent == nil && appState.cryptoAgentError == nil {
                        GlowCard {
                            HStack(spacing: 12) {
                                ProgressView().tint(DS.lime)
                                Text("Yükleniyor…").font(.subheadline).foregroundStyle(DS.mut)
                            }
                        }
                    }
                    if side == .lev, let a = appState.cryptoAgent?.kaldirac {
                        LevAccountSection(a: a, live: stream.prices)
                    } else if side == .spot, let a = appState.cryptoAgent?.spot {
                        SpotAccountSection(a: a, live: stream.prices)
                    } else if side == .sepet, let a = appState.cryptoAgent?.sepet {
                        SepetAccountSection(a: a, live: stream.prices)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await appState.refreshCryptoAgent() }
            .task(id: subsKey) {
                PriceStream.shared.use(owner: "agent", bases: subsKey.split(separator: ",").map(String.init))
            }
            .onDisappear { PriceStream.shared.release(owner: "agent") }
            .task {
                await appState.refreshCryptoAgent(silent: true)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if Task.isCancelled { break }
                    await appState.refreshCryptoAgent(silent: true)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .coptcOpenAgent)) { note in
                if let s = note.object as? String { side = s == "spot" ? .spot : .lev }
            }
        }
    }
}

private func usdt(_ v: Double?, _ d: Int = 2) -> String { DS.num(v, digits: d) }

/// Fiyat biçimi: büyük fiyatta az, küçük fiyatta (DOGE, XLM…) çok basamak.
private func px(_ v: Double?) -> String {
    guard let v else { return "—" }
    let a = abs(v)
    return DS.num(v, digits: a >= 1000 ? 0 : (a >= 1 ? 2 : (a >= 0.01 ? 4 : 6)))
}

private func shortDate(_ s: String?) -> String {
    guard let s, s.count >= 10 else { return s ?? "—" }
    let p = s.prefix(10).split(separator: "-")
    return p.count == 3 ? "\(p[2]).\(p[1]).\(p[0].suffix(2))" : String(s.prefix(10))
}

private func chip(_ k: String, _ v: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(k).font(.system(size: 10, weight: .medium)).foregroundStyle(DS.mut)
        Text(v)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
}

// MARK: - Kaldıraçlı

struct LevAccountSection: View {
    let a: LevAccount
    var live: [String: Double] = [:]

    /// Sunucudaki formülle aynı: 2.000 USDT pozisyon, iki yön %0,05 komisyon, teminatla sınırlı (fonlama hariç).
    private func livePnl(_ t: LevTrade) -> Double? {
        guard t.acik == true, let px = live[t.coin], let e = t.girisFiyat, e > 0 else { return t.shownPnl }
        let d: Double = t.isLong ? 1 : -1
        return max(2000 * (d * (px / e - 1) - 0.001), -200)
    }

    private func stopGap(_ t: LevTrade) -> Double? {
        guard let px = live[t.coin] ?? t.sonFiyat, let st = t.stop, px > 0 else { return nil }
        return (t.isLong ? (px - st) : (st - px)) / px * 100
    }

    private var openLive: Double {
        (a.acik ?? []).reduce(0) { $0 + (livePnl($1) ?? 0) }
    }
    private var equity: Double? { a.kasa.map { $0 + openLive } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let e = a.error, a.ok == false { Text(e).font(.footnote).foregroundStyle(DS.red) }
            section("Açık pozisyonlar", trailing: "\((a.acik ?? []).count)/\(a.maxPoz ?? 2)") {
                if (a.acik ?? []).isEmpty {
                    Text("Açık pozisyon yok").font(.footnote).foregroundStyle(DS.mut).padding(.horizontal, 4)
                }
                ForEach(a.acik ?? []) { t in tradeRow(t) }
            }
            GlowCard(glow: DS.lime, glow2: DS.purple) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "bolt.fill", size: 44, tint: DS.lime, ring: DS.lime.opacity(0.6))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kağıt kasa · 10x").font(.system(size: 13)).foregroundStyle(DS.mut)
                            Text("Başlangıç \(usdt(a.baslangicKasa, 0)) USDT · \(shortDate(a.baslangic))")
                                .font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                        Spacer()
                        if a.durdur == true { SignalPill(text: "DUR", color: DS.red, filled: true) }
                    }
                    BigNumber(value: usdt(equity ?? a.ozkaynak, 0), unit: "USDT", size: 48)
                    let pnl = (equity ?? a.ozkaynak ?? 0) - (a.baslangicKasa ?? 3000)
                    let pct = pnl / (a.baslangicKasa ?? 3000) * 100
                    HStack(spacing: 8) {
                        Text(DS.pct(pct)).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.pnl(pct))
                        Text("\(usdt(pnl)) USDT").font(.system(size: 13)).foregroundStyle(DS.mut)
                    }
                    HStack(spacing: 10) {
                        chip("Kasa", usdt(a.kasa, 0))
                        chip("Açık k/z", usdt(openLive))
                        chip("Teminat", "\(usdt(a.kullanilanTeminat, 0))/\(usdt(a.teminatMax ?? 400, 0))")
                    }
                }
            }
            if let d = a.durum { AgentStatusCard(status: d) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(a.coinList ?? ["BTC", "ETH"], id: \.self) { c in coinTile(c) }
            }
            if let bars = barsData, !bars.isEmpty {
                GlowCard(glow: DS.green, glow2: DS.purple) {
                    VStack(alignment: .leading, spacing: 14) {
                        CardTitle(icon: "chart.bar.xaxis", title: "Son işlemler", trailing: "USDT")
                        GradientBars(bars: bars, height: 140)
                    }
                }
            }
            section("İşlem geçmişi", trailing: "\(a.kapananN ?? 0) kapanan\(a.isabet.map { " · isabet %\(Int($0))" } ?? "")") {
                if (a.kapanan ?? []).isEmpty {
                    RowCard { Text("Henüz kapanan işlem yok").font(.footnote).foregroundStyle(DS.mut) }
                }
                ForEach(a.kapanan ?? []) { t in tradeRow(t) }
            }
            if let r = a.kurallar {
                Text(r).font(.system(size: 10)).foregroundStyle(DS.mut).padding(.horizontal, 4)
            }
        }
    }

    private var barsData: [GradientBars.Bar]? {
        let rows = (a.kapanan ?? []).prefix(8)
        return rows.reversed().map { .init(id: $0.id, label: $0.coin, value: $0.pnl ?? 0) }
    }

    private func coinTile(_ c: String) -> some View {
        let info = a.coins?[c]
        let up = info?.trend == "YUKARI"
        let content = VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(c).font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(up ? Color.black : DS.ink)
                Spacer()
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                    .foregroundStyle(up ? Color.black : DS.red)
            }
            Text(px(live[c] ?? a.fiyatlar?[c] ?? info?.kapanis))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(up ? Color.black : DS.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("SMA50 \(px(info?.sma50)) · \(up ? "üstünde" : "altında")")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(up ? Color.black.opacity(0.65) : DS.mut)
        }
        return Group {
            if up { LimeCard(padding: 14) { content } } else { GlowCard(glow: DS.red, glow2: DS.purple, padding: 14) { content } }
        }
    }

    private func tradeRow(_ t: LevTrade) -> some View {
        RowCard {
            HStack(spacing: 12) {
                SymbolAvatar(text: t.coin, size: 42, tint: t.isLong ? DS.lime : DS.red)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(t.coin).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
                        SignalPill(text: t.yon ?? "", color: t.isLong ? DS.lime : DS.red)
                        if t.acik != true, let n = t.neden {
                            Text(n).font(.system(size: 10)).foregroundStyle(n == "stop" ? Color.orange : DS.mut)
                        }
                    }
                    Text(t.acik == true
                         ? "Giriş \(px(t.girisFiyat)) · stop \(px(t.stop)) · \(shortDate(t.giris))"
                         : "\(px(t.girisFiyat)) → \(px(t.cikisFiyat)) · \(shortDate(t.giris))–\(shortDate(t.cikis))")
                        .font(.system(size: 11)).foregroundStyle(DS.mut).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 3) {
                    let p = livePnl(t)
                    Text("\(usdt(p)) $")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(DS.pnl(p))
                    if t.acik == true {
                        Text("anlık \(px(live[t.coin] ?? t.sonFiyat))").font(.system(size: 10)).foregroundStyle(DS.mut)
                        if let g = stopGap(t) {
                            Text(String(format: "stopa %%%.2f", g))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(g < 1.5 ? Color.orange : DS.mut)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func section<C: View>(_ title: String, trailing: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title, trailing: trailing)
            content()
        }
    }
}

// MARK: - Kaldıraçsız

struct SpotAccountSection: View {
    let a: SpotAccount
    var live: [String: Double] = [:]

    private func value(_ p: SpotPosition) -> Double? {
        guard let px = live[p.coin], let n = p.adet else { return p.deger }
        return n * px
    }
    private func pct(_ p: SpotPosition) -> Double? {
        guard let px = live[p.coin], let g = p.giris, g > 0 else { return p.karPct }
        return (px / g - 1) * 100
    }
    private var invested: Double { (a.poz ?? []).reduce(0) { $0 + (value($1) ?? 0) } }
    private var total: Double? { a.nakit.map { $0 + invested } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let e = a.error, a.ok == false { Text(e).font(.footnote).foregroundStyle(DS.red) }
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Açık pozisyonlar", trailing: "\((a.poz ?? []).count)")
                if (a.poz ?? []).isEmpty {
                    Text("Açık pozisyon yok · portföy USDT'de").font(.footnote).foregroundStyle(DS.mut).padding(.horizontal, 4)
                }
                ForEach(a.poz ?? []) { p in
                    RowCard {
                        HStack(spacing: 12) {
                            SymbolAvatar(text: p.coin, size: 42)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.coin).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
                                Text("Giriş \(px(p.giris)) · \(shortDate(p.tarih))").font(.system(size: 11)).foregroundStyle(DS.mut)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(DS.pct(pct(p))).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(DS.pnl(pct(p)))
                                Text("\(usdt(value(p), 0)) $ · \(usdt(live[p.coin] ?? p.sonFiyat, 4))").font(.system(size: 11)).foregroundStyle(DS.mut)
                            }
                        }
                    }
                }
            }
            GlowCard(glow: DS.green, glow2: DS.lime) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "leaf.fill", size: 44, tint: DS.lime, ring: DS.lime.opacity(0.6))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kağıt portföy · kaldıraçsız").font(.system(size: 13)).foregroundStyle(DS.mut)
                            Text("Başlangıç \(usdt(a.baslangicKasa, 0)) USDT").font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                    }
                    BigNumber(value: usdt(total ?? a.deger, 0), unit: "USDT", size: 48)
                    let base = a.baslangicKasa ?? 100_000
                    let pnl = (total ?? a.deger ?? base) - base
                    HStack(spacing: 8) {
                        Text(DS.pct(pnl / base * 100)).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.pnl(pnl))
                        Text("\(usdt(pnl, 0)) USDT").font(.system(size: 13)).foregroundStyle(DS.mut)
                    }
                    HStack(spacing: 10) {
                        chip("Nakit", usdt(a.nakit, 0))
                        chip("Coinlerde", usdt(invested, 0))
                        chip("Pozisyon", "\((a.poz ?? []).count)")
                    }
                }
            }
            if let d = a.durum { AgentStatusCard(status: d) }
            GlowCard {
                VStack(alignment: .leading, spacing: 16) {
                    CardTitle(icon: "chart.pie.fill", title: "Doluluk", trailing: a.btcIzin == true ? "kırılım açık" : "kırılım kapalı")
                    GradientRing(progress: (a.dolulukPct ?? 0) / 100, lineWidth: 20,
                                 center: "%\(Int(a.dolulukPct ?? 0))", caption: "yatırımda")
                        .frame(width: 170, height: 170)
                        .frame(maxWidth: .infinity)
                    if let cek = a.cekirdek, !cek.isEmpty {
                        HStack(spacing: 10) {
                            ForEach(cek.keys.sorted(), id: \.self) { c in
                                let i = cek[c]
                                chip("\(c) · \(i?.durum ?? "—")", "SMA50 \(px(i?.sma50))")
                            }
                        }
                    }
                    Text(a.btcIzin == true
                         ? "BTC SMA100 üstünde: likit 20 coinde kırılım girişlerine izin var."
                         : "BTC SMA100 (\(usdt(a.btcSma100, 0))) altında: yeni kırılım girişi yok, para USDT'de bekliyor.")
                        .font(.system(size: 11)).foregroundStyle(DS.mut)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "İşlem geçmişi", trailing: "\(a.satisN ?? 0) satış\(a.isabet.map { " · isabet %\(Int($0))" } ?? "")")
                if (a.defter ?? []).isEmpty {
                    RowCard { Text("Henüz işlem yok").font(.footnote).foregroundStyle(DS.mut) }
                }
                ForEach(a.defter ?? []) { t in
                    let buy = t.islem == "AL"
                    RowCard {
                        HStack(spacing: 12) {
                            SymbolAvatar(text: t.coin, size: 38, tint: buy ? DS.lime : DS.red)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(t.coin).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink)
                                    SignalPill(text: buy ? "AL" : "SAT", color: buy ? DS.lime : DS.red)
                                }
                                Text("\(shortDate(t.tarih)) · \(usdt(t.fiyat, 4))").font(.system(size: 11)).foregroundStyle(DS.mut)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                if let k = t.karPct {
                                    Text(DS.pct(k)).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.pnl(k))
                                }
                                Text("\(usdt(t.usdt, 0)) $").font(.system(size: 11)).foregroundStyle(DS.mut)
                            }
                        }
                    }
                }
            }
            if let r = a.kurallar {
                Text(r).font(.system(size: 10)).foregroundStyle(DS.mut).padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Trend Sepeti

struct SepetAccountSection: View {
    let a: SepetAccount
    var live: [String: Double] = [:]

    /// 1000PEPE gibi coinlerde canlı akışın birimi farklı: sunucudaki son fiyat kullanılır.
    private func price(_ p: SepetPosition) -> Double? {
        p.coin.hasPrefix("1000") ? p.sonFiyat : (live[p.coin] ?? p.sonFiyat)
    }
    private func size(_ p: SepetPosition) -> Double { abs((p.adet ?? 0) * (price(p) ?? 0)) }
    private func pnl(_ p: SepetPosition) -> Double {
        guard let x = price(p), let g = p.giris, let n = p.adet else { return 0 }
        return n * (x - g)
    }
    private var poz: [SepetPosition] { a.poz ?? [] }
    private var open: Double { poz.reduce(0) { $0 + pnl($1) } }
    private var equity: Double? { a.kasa.map { $0 + open } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let e = a.error, a.ok == false { Text(e).font(.footnote).foregroundStyle(DS.red) }
            GlowCard(glow: DS.lime, glow2: DS.purple) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "basket.fill", size: 44, tint: DS.lime, ring: DS.lime.opacity(0.6))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kağıt kasa · iki yönlü").font(.system(size: 13)).foregroundStyle(DS.mut)
                            Text("Başlangıç \(usdt(a.baslangicKasa, 0)) USDT · \(shortDate(a.baslangic))")
                                .font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                        Spacer()
                        if a.durdur == true { SignalPill(text: "DUR", color: DS.red, filled: true) }
                    }
                    BigNumber(value: usdt(equity ?? a.ozkaynak, 0), unit: "USDT", size: 48)
                    let base = a.baslangicKasa ?? 10_000
                    let k = (equity ?? a.ozkaynak ?? base) - base
                    HStack(spacing: 8) {
                        Text(DS.pct(k / base * 100)).font(.system(size: 14, weight: .bold)).foregroundStyle(DS.pnl(k))
                        Text("\(usdt(k)) USDT").font(.system(size: 13)).foregroundStyle(DS.mut)
                    }
                    HStack(spacing: 10) {
                        chip("Long", usdt(poz.filter { $0.isLong }.reduce(0) { $0 + size($1) }, 0))
                        chip("Short", usdt(poz.filter { !$0.isLong }.reduce(0) { $0 + size($1) }, 0))
                        chip("Açık k/z", usdt(open))
                    }
                }
            }
            SectionLabel(text: "Açık pozisyonlar", trailing: "\(poz.count)")
            if poz.isEmpty {
                Text("Açık pozisyon yok").font(.footnote).foregroundStyle(DS.mut).padding(.horizontal, 4)
            }
            ForEach(poz) { p in
                RowCard {
                    HStack(spacing: 12) {
                        SymbolAvatar(text: p.coin, size: 42, tint: p.isLong ? DS.lime : DS.red)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(p.coin).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
                                SignalPill(text: p.yon ?? "", color: p.isLong ? DS.lime : DS.red)
                            }
                            Text("Giriş \(px(p.giris)) · \(shortDate(p.tarih))").font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(usdt(pnl(p))) $").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(DS.pnl(pnl(p)))
                            Text("\(usdt(size(p), 0)) $ · \(px(price(p)))").font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                    }
                }
            }
            SectionLabel(text: "İşlem geçmişi", trailing: "son \((a.defter ?? []).count)")
            ForEach(a.defter ?? []) { t in
                let buy = t.yon == "AL"
                RowCard {
                    HStack(spacing: 12) {
                        SymbolAvatar(text: t.coin, size: 38, tint: buy ? DS.lime : DS.red)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(t.coin).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink)
                                SignalPill(text: t.yon ?? "", color: buy ? DS.lime : DS.red)
                            }
                            Text("\(shortDate(t.tarih)) · \(px(t.fiyat))").font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            if let k = t.kar, k != 0 {
                                Text("\(usdt(k)) $").font(.system(size: 14, weight: .bold)).foregroundStyle(DS.pnl(k))
                            }
                            Text("\(usdt(t.usdt, 0)) $").font(.system(size: 11)).foregroundStyle(DS.mut)
                        }
                    }
                }
            }
            if let r = a.kurallar {
                Text(r).font(.system(size: 10)).foregroundStyle(DS.mut).padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Durum kartı

/// Her iki hesapta: neden bekliyor, hangi seviyede sinyal gelir (metinler sunucudan).
struct AgentStatusCard: View {
    let status: AgentStatus

    private func tint(_ d: String?) -> Color {
        let u = (d ?? "").uppercased()
        if u.hasPrefix("AÇIK") || u == "TUT" { return DS.lime }
        if u == "KAPALI" { return DS.red }
        return DS.mut
    }

    var body: some View {
        GlowCard(glow: DS.purple, glow2: DS.lime) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(icon: "hourglass", title: "Durum", trailing: nil)
                if let o = status.ozet {
                    Text(o).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.ink)
                }
                ForEach(status.satirlar ?? []) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(r.coin).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
                            if let d = r.durum, !d.isEmpty { SignalPill(text: d, color: tint(d)) }
                            Spacer()
                            if let u = r.uzaklikPct {
                                Text(DS.pct(u)).font(.system(size: 12, weight: .bold)).foregroundStyle(DS.pnl(u))
                            }
                        }
                        if let m = r.metin {
                            Text(m).font(.system(size: 11)).foregroundStyle(DS.mut)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let k = status.kontrol {
                    Text(k).font(.system(size: 10)).foregroundStyle(DS.mut)
                }
            }
        }
    }
}
