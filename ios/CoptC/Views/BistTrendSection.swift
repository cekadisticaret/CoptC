import SwiftUI

/// BIST sekmesi · Trend-20 — sinyaller (AL / SAT / TUT) ve kağıt portföy.
struct BistTrendSection: View {
    let feed: BistPaperFeed?
    let error: String?
    var streaming = false
    /// Açık pozisyonların altına eklenen içerik (ikinci portföy kartı)
    var afterPositions: AnyView?

    private var sig: BistTrendSignals? { feed?.signals }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error, !error.isEmpty {
                Text(error).font(.footnote).foregroundStyle(DS.red)
            }
            if feed == nil && (error ?? "").isEmpty {
                GlowCard {
                    HStack(spacing: 12) {
                        ProgressView().tint(DS.lime)
                        Text("Trend-20 yükleniyor…")
                            .font(.subheadline)
                            .foregroundStyle(DS.mut)
                    }
                }
            }
            if let feed {
                heroCard(feed)
                positionsSection(feed)
                waitingSection(feed)
                if let afterPositions { afterPositions }
                HStack(alignment: .top, spacing: 12) {
                    signalTile(title: "AL", count: sig?.al?.count ?? 0, rows: sig?.al ?? [], lime: true)
                    signalTile(title: "SAT", count: sig?.sat?.count ?? 0, rows: sig?.sat ?? [], lime: false)
                }
                ringCard(feed)
                regimeCard
                barsCard(feed.positions ?? [])
                signalList("Sinyaller · sonraki açılış", al: sig?.al ?? [], sat: sig?.sat ?? [])
                pendingSection(feed.pending ?? [])
                tradesSection(feed)
                if let rules = sig?.rules {
                    Text(rules)
                        .font(.system(size: 10))
                        .foregroundStyle(DS.mut)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    // MARK: kahraman kart

    private func heroCard(_ f: BistPaperFeed) -> some View {
        GlowCard(glow: DS.lime, glow2: DS.green) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: "chart.bar.fill", size: 44, tint: DS.lime, ring: DS.lime.opacity(0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kağıt portföy")
                            .font(.system(size: 13))
                            .foregroundStyle(DS.mut)
                        Text("Başlangıç \(DS.num(f.startCash, digits: 0)) TL · \(f.started ?? "—")")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.mut)
                    }
                }
                Text("Toplam değer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.mut)
                BigNumber(value: DS.num(f.equity), unit: "TL", size: 46)
                openPnlBox(f)
                HStack(spacing: 8) {
                    Text("Başlangıçtan beri")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.mut)
                    Text("\(signedTL(f.pnl)) · \(DS.pct(f.pnlPct))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(gainColor(f.pnl))
                }
                HStack(spacing: 10) {
                    chip("Nakit", "\(DS.num(f.cash, digits: 0)) TL")
                    chip("Doluluk", f.maxSlots.map { "\((f.positions ?? []).count)/\($0)" } ?? sig?.slots ?? "\((f.positions ?? []).count)")
                    chip("Kazanma", f.winRate.map { String(format: "%%%.0f", $0) } ?? "—")
                }
            }
        }
    }

    /// Açık pozisyonların toplam kâr/zararı (TL ve %).
    private func openPnlBox(_ f: BistPaperFeed) -> some View {
        let rows = f.positions ?? []
        let tl = f.openPnlTl ?? rows.reduce(0) { $0 + ($1.profit ?? 0) }
        let cost = rows.reduce(0) { $0 + ($1.value ?? 0) - ($1.profit ?? 0) }
        let pct = f.openPnlPct ?? (cost > 0 ? tl / cost * 100 : 0)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Açık kâr/zarar")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.mut)
            HStack(alignment: .firstTextBaseline) {
                Text(signedTL(tl))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Text(DS.pct(pct))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(gainColor(tl))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
    }

    private func chip(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DS.mut)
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

    // MARK: AL / SAT kutuları (ikinci tasarımdaki Income / Outcome)

    @ViewBuilder
    private func signalTile(title: String, count: Int, rows: [BistTrendRow], lime: Bool) -> some View {
        let inner = VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: lime ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(lime ? Color.black : DS.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(lime ? Color.black.opacity(0.12) : Color.white.opacity(0.08)))
                Spacer()
                Text(sig?.barDate ?? "")
                    .font(.system(size: 10))
                    .foregroundStyle(lime ? Color.black.opacity(0.6) : DS.mut)
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(lime ? Color.black.opacity(0.75) : DS.mut)
            Text("\(count)")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(lime ? Color.black : DS.ink)
            Text(rows.isEmpty ? "sinyal yok" : rows.prefix(3).map(\.symbol).joined(separator: " · "))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(lime ? Color.black.opacity(0.7) : DS.mut)
                .lineLimit(1)
        }
        if lime {
            LimeCard(padding: 16) { inner }
        } else {
            GlowCard(glow: DS.red, glow2: DS.purple, padding: 16) { inner }
        }
    }

    // MARK: halka

    private func ringCard(_ f: BistPaperFeed) -> some View {
        let n = (f.positions ?? []).count
        let invested = max(0, (f.equity ?? 0) - (f.cash ?? 0))
        // Sunucu üst sınır göndermezse sabit sayı yazma: halka hissedeki para oranını gösterir.
        let share = invested / max(f.equity ?? 0, 1)
        let progress = f.maxSlots.map { Double(n) / Double(max($0, 1)) } ?? share
        return GlowCard {
            VStack(alignment: .leading, spacing: 16) {
                CardTitle(icon: "chart.pie.fill", title: "Portföy dağılımı", trailing: f.maxSlots.map { "\($0) slot" } ?? "\(n) hisse")
                GradientRing(progress: progress, lineWidth: 20, center: "\(n)", caption: "pozisyon")
                    .frame(width: 180, height: 180)
                    .frame(maxWidth: .infinity)
                HStack {
                    legend(color: DS.lime, title: "Hisse", value: DS.num(invested, digits: 0))
                    Spacer()
                    legend(color: Color.white.opacity(0.85), title: "Nakit", value: DS.num(f.cash, digits: 0))
                }
            }
        }
    }

    private func legend(color: Color, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(title).font(.system(size: 13)).foregroundStyle(DS.mut)
            }
            BigNumber(value: value, unit: "TL", size: 24)
        }
    }

    // MARK: XU100

    private var regimeCard: some View {
        let on = sig?.xu100On == true
        let x = sig?.xu100 ?? 0
        let s = sig?.xu100Sma100 ?? 0
        let ratio = s > 0 ? x / s : 0
        return GlowCard(glow: on ? DS.green : DS.red, glow2: DS.purple) {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(icon: "waveform.path.ecg", title: "XU100 trend")
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(value: DS.num(sig?.xu100, digits: 0), size: 36)
                    Spacer()
                    SignalPill(text: on ? "AÇIK" : "KAPALI", color: on ? DS.lime : DS.red, filled: true)
                }
                GradientMeter(progress: ratio / 1.2)
                HStack {
                    Text("SMA100 \(DS.num(sig?.xu100Sma100, digits: 0))")
                    Spacer()
                    Text(String(format: "%%%.1f", (ratio - 1) * 100))
                        .foregroundStyle(DS.pnl(ratio - 1))
                }
                .font(.system(size: 12))
                .foregroundStyle(DS.mut)
                Text(on ? "Endeks ortalamanın üstünde — yeni girişlere izin var." : "Endeks SMA100 altında — yeni giriş yok, mevcutlar kurala göre tutulur.")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.mut)
            }
        }
    }

    // MARK: çubuk grafik

    private func barsCard(_ rows: [BistPaperPosition]) -> some View {
        GlowCard(glow: DS.green, glow2: DS.purple) {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(icon: "chart.bar.xaxis", title: "Pozisyon getirileri", trailing: "\(rows.count) açık")
                if rows.isEmpty {
                    Text("Açık pozisyon yok — ilk alım bir sonraki açılışta (10:15).")
                        .font(.footnote)
                        .foregroundStyle(DS.mut)
                        .padding(.vertical, 20)
                } else {
                    GradientBars(bars: rows.prefix(8).map { .init(id: $0.symbol, label: $0.symbol, value: $0.pnlPct ?? 0) })
                }
            }
        }
    }

    // MARK: listeler

    private func signalList(_ title: String, al: [BistTrendRow], sat: [BistTrendRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: title, trailing: sig?.barDate)
            if al.isEmpty && sat.isEmpty {
                RowCard {
                    Text("Bu kapanışta yeni AL/SAT sinyali yok").font(.footnote).foregroundStyle(DS.mut)
                }
            }
            ForEach(al) { r in signalRow(r, side: "AL") }
            ForEach(sat) { r in signalRow(r, side: "SAT") }
        }
    }

    private func signalRow(_ r: BistTrendRow, side: String) -> some View {
        let isBuy = side == "AL"
        return RowCard {
            HStack(spacing: 12) {
                SymbolAvatar(text: r.symbol, tint: isBuy ? DS.lime : DS.red)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(r.symbol)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        SignalPill(text: side, color: isBuy ? DS.lime : DS.red)
                    }
                    Text("SMA100 \(DS.num(r.sma100)) · 6 ay \(DS.pct(r.mom6m, digits: 1))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(DS.num(r.close)) TL")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.ink)
                    Text("açılışta")
                        .font(.system(size: 10))
                        .foregroundStyle(DS.mut)
                }
            }
        }
    }

    private func positionsSection(_ f: BistPaperFeed) -> some View {
        let rows = f.positions ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Açık pozisyonlar")
                if !rows.isEmpty { liveBadge(f) }
            }
            if rows.isEmpty {
                RowCard { Text("Açık pozisyon yok").font(.footnote).foregroundStyle(DS.mut) }
            }
            ForEach(rows) { p in positionCard(p) }
            if !rows.isEmpty {
                Text("Fiyatlar Yahoo'dan, yaklaşık \(f.priceDelayMin ?? 15) dk gecikmeli. Kâr/zarar, alış komisyonu dahil maliyete göredir.")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.mut)
                    .padding(.horizontal, 4)
            }
        }
    }

    /// CANLI: seans açık, socket bağlı ve fiyat akıştan/uçtan geliyor.
    private func liveBadge(_ f: BistPaperFeed) -> some View {
        let open = f.sessionOpen == true
        let on = open && streaming && (f.positions ?? []).contains { $0.live == true }
        return SignalPill(text: on ? "● CANLI" : (open ? "BAĞLANIYOR" : "SEANS KAPALI"), color: on ? DS.green : DS.mut)
    }

    private func positionCard(_ p: BistPaperPosition) -> some View {
        let tint = gainColor(p.profit)
        return GlowCard(glow: tint, glow2: DS.olive) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    SymbolAvatar(text: p.symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.symbol)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        Text("\(DS.num(Double(p.qty ?? 0), digits: 0)) lot · değer \(DS.num(p.value)) TL")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.mut)
                    }
                    Spacer(minLength: 4)
                    SignalPill(text: (p.profit ?? 0) < 0 ? "ZARAR" : "KÂR", color: tint, filled: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(signedTL(p.profit))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 4)
                    Text(DS.pct(p.pnlPct))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundStyle(tint)
                HStack(alignment: .top, spacing: 10) {
                    priceBox("Alış fiyatı", p.entryPrice, note: shortDate(p.entryDate))
                    priceBox(p.live == true ? "Güncel fiyat" : "Son kayıtlı fiyat", p.price, note: shortDate(p.lastPriceTime))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func priceBox(_ title: String, _ price: Double?, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.mut)
            Text("\(DS.num(price)) TL")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(DS.mut)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.35)))
    }

    private func gainColor(_ v: Double?) -> Color {
        guard let v, v != 0 else { return DS.mut }
        return v > 0 ? DS.green : DS.red
    }

    private func signedTL(_ v: Double?) -> String {
        guard let v else { return "—" }
        return (v > 0 ? "+" : "") + DS.num(v) + " TL"
    }

    /// "2026-12-22T10:08:25+03:00" → "22.12.2026 10:08" · "2026-12-21" → "21.12.2026"
    private func shortDate(_ iso: String?) -> String {
        guard let iso, iso.count >= 10 else { return "—" }
        let day = iso.prefix(10).split(separator: "-").reversed().joined(separator: ".")
        return iso.count >= 16 ? day + " " + String(iso.dropFirst(11).prefix(5)) : day
    }

    /// AL sinyali veren ama nakit yetmediği için alınamayan hisseler.
    @ViewBuilder
    private func waitingSection(_ f: BistPaperFeed) -> some View {
        let rows = f.bekleyen ?? []
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Bütçe bekleyen hisseler", trailing: "\(rows.count)")
                RowCard {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                        Text("Alınacak hisse hazır ama nakit yetmiyor: \(DS.num(f.cash, digits: 0)) TL var, hisse başı \(DS.num(f.slotTl, digits: 0)) TL gerekiyor. Bir hisse satılınca sıradaki alınır.")
                            .font(.system(size: 13))
                            .foregroundStyle(DS.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(rows) { r in
                    RowCard {
                        HStack(spacing: 12) {
                            SymbolAvatar(text: r.symbol, size: 38, tint: Color.orange)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(r.rank ?? 0). \(r.symbol)")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(DS.ink)
                                Text("Sinyal \(shortDate(r.since)) · 6 ay \(DS.pct(r.mom6m, digits: 1))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DS.mut)
                            }
                            Spacer()
                            Text("\(DS.num(r.close)) TL")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(DS.ink)
                        }
                    }
                }
            }
        }
    }

    private func pendingSection(_ rows: [BistPaperOrder]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Bekleyen emirler", trailing: rows.isEmpty ? nil : "10:15 açılış")
            if rows.isEmpty {
                RowCard { Text("Bekleyen emir yok").font(.footnote).foregroundStyle(DS.mut) }
            }
            ForEach(rows) { o in
                let buy = o.side == "AL"
                RowCard {
                    HStack(spacing: 12) {
                        SymbolAvatar(text: o.symbol, size: 36, tint: buy ? DS.lime : DS.red)
                        Text(o.symbol)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.ink)
                        SignalPill(text: buy ? "AL" : "SAT", color: buy ? DS.lime : DS.red)
                        Spacer()
                        Text("OPERATING")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.orange)
                    }
                }
            }
        }
    }

    private func tradesSection(_ f: BistPaperFeed) -> some View {
        let rows = f.trades ?? []
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "İşlem geçmişi", trailing: "\(f.closed ?? 0) kapanan")
            if rows.isEmpty {
                RowCard { Text("Henüz kapanan işlem yok").font(.footnote).foregroundStyle(DS.mut) }
            }
            ForEach(rows.prefix(40)) { t in
                RowCard {
                    HStack(spacing: 12) {
                        SymbolAvatar(text: t.symbol, size: 38, tint: (t.pnl ?? 0) >= 0 ? DS.lime : DS.red)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DS.ink)
                            Text("\(t.entryDate ?? "—") → \(t.exitDate ?? "—") · \(t.qty ?? 0) lot")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.mut)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(DS.pct(t.pnlPct))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(DS.pnl(t.pnl))
                            Text("\(DS.num(t.pnl, digits: 0)) TL")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.mut)
                        }
                    }
                }
            }
        }
    }
}
