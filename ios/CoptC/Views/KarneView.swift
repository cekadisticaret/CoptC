import SwiftUI

/// Karne — bütün kağıt modeller yan yana. Yalnız okur, işlem açmaz, bildirim göndermez.
struct KarneView: View {
    @EnvironmentObject private var appState: AppState
    @State private var unit: KarneUnit = .usdt

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "Model", accent: "Karnesi",
                                 subtitle: "Bütün kağıt portföyler aynı günden başlar, saat başı ölçülür",
                                 icon: "chart.bar.fill", loading: appState.isLoading)
                    PillTabs(items: KarneUnit.allCases, selection: $unit, title: { $0.title })
                    if let err = appState.karneError {
                        Text(err).font(.footnote).foregroundStyle(DS.red)
                    }
                    if let feed = appState.karne {
                        KarneBoard(feed: feed, unit: unit)
                    } else if appState.karneError == nil {
                        GlowCard {
                            HStack(spacing: 12) {
                                ProgressView().tint(DS.lime)
                                Text("Yükleniyor…").font(.subheadline).foregroundStyle(DS.mut)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await appState.refreshKarne() }
            .task {
                await appState.refreshKarne(silent: true)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 300_000_000_000)
                    if Task.isCancelled { break }
                    await appState.refreshKarne(silent: true)
                }
            }
        }
    }
}

struct KarneBoard: View {
    let feed: KarneFeed
    let unit: KarneUnit

    /// Bu süreden önce sıralamaya bakıp karar verilmez.
    private static let minDays = 180

    private var models: [KarneModel] {
        (feed.modeller ?? []).filter { $0.birim == unit.rawValue }.sorted { ($0.getiri ?? 0) > ($1.getiri ?? 0) }
    }
    private var refs: [KarneRef] { (feed.olcutler ?? []).filter { $0.birim == unit.rawValue } }
    private var days: Int { feed.gun ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if (feed.modeller ?? []).isEmpty {
                RowCard { Text("Karne ilk ölçümü bekliyor.").font(.subheadline).foregroundStyle(DS.mut) }
            } else {
                summary
                SectionLabel(text: "Sıralama", trailing: karneTime(feed.an).map { "Son ölçüm \($0)" })
                ForEach(Array(models.enumerated()), id: \.element.id) { i, m in
                    KarneModelCard(model: m, rank: i + 1, ref: refs.first)
                }
                Text("Gerçek para yok, hepsi kağıt hesap. TL ve USDT sonuçları birbiriyle kıyaslanmaz, çünkü TL'nin faizi ve değer kaybı farklıdır.")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.mut)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summary: some View {
        GlowCard(glow: DS.lime) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(icon: "hourglass",
                          title: days < Self.minDays ? "Kazanan için erken" : "Süre yeterli",
                          trailing: "\(days). gün")
                Text("\((feed.modeller ?? []).count) model yan yana koşunca biri sırf şansla öne geçer. En az \(Self.minDays / 30) ay izle. Getiri “şans payı”nın içindeyse bir şey kanıtlamaz.")
                    .font(.system(size: 13))
                    .foregroundStyle(DS.mut)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(refs) { r in
                    KarneLine(name: r.ad, value: DS.pct(r.getiri), color: DS.pnl(r.getiri))
                }
            }
        }
    }
}

struct KarneModelCard: View {
    let model: KarneModel
    let rank: Int
    var ref: KarneRef? = nil
    @State var open = false

    var body: some View {
        RowCard {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let idea = model.fikir { note(idea) }
                KarneCurve(points: model.egri ?? [], ref: ref)
                HStack(alignment: .top, spacing: 8) {
                    stat("Şans payı", "±\(DS.num(model.sans, digits: 1))%", model.withinLuck ? "içinde" : "dışına çıktı")
                    stat("Maks. düşüş", "\(DS.num(abs(model.gercekDusus ?? 0), digits: 1))%", "\(model.gun ?? 0). gün")
                    stat("İşlem", "\(model.islem ?? 0)", model.positions.isEmpty ? "açık yok" : "\(model.positions.count) açık")
                }
                .fixedSize(horizontal: false, vertical: true)
                if let text = model.not { note(text) }
                Button { open.toggle() } label: {
                    HStack {
                        Text("Kural, geçmiş test ve pozisyonlar").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(DS.ink)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open ? "açık" : "kapalı")
                if open { details }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(DS.ink)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.cardHi))
            VStack(alignment: .leading, spacing: 5) {
                Text(model.ad)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if model.yeni == true || model.hata != nil {
                    HStack(spacing: 6) {
                        if model.yeni == true { SignalPill(text: "YENİ", color: DS.lime) }
                        if model.hata != nil { SignalPill(text: "ÖLÇÜLEMEDİ", color: DS.red) }
                    }
                }
            }
            Spacer(minLength: 4)
            Text(DS.pct(model.getiri))
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .foregroundStyle(DS.pnl(model.getiri))
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let rule = model.kural { note("Kural: \(rule).") }
            if let test = model.test { note("Geçmiş test: \(test) Gerçekte daha düşük olması beklenir.") }
            if model.kural == nil && model.test == nil && model.positions.isEmpty { note("Açık pozisyon yok.") }
            ForEach(Array(model.positions.enumerated()), id: \.offset) { _, p in
                KarneLine(name: p.title + (p.tutar.map { ", \(DS.num($0, digits: 0)) \(model.birim)" } ?? ""),
                          value: p.kz.map { "\($0 > 0 ? "+" : "")\(DS.num($0)) \(model.birim)" } ?? "—",
                          color: DS.pnl(p.kz))
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(DS.mut)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func stat(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.mut)
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(DS.ink)
            Text(sub).font(.system(size: 11)).foregroundStyle(DS.mut)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.35)))
    }
}

struct KarneLine: View {
    let name: String
    let value: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(DS.ink)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).foregroundStyle(color)
        }
        .font(.system(size: 13))
    }
}

/// Modelin çizgisi parlak, ölçütünki gri; ikisi de aynı günlerde ve aynı ölçekte.
struct KarneCurve: View {
    let points: [KarnePoint]
    var ref: KarneRef? = nil

    private var refByDay: [String: Double] {
        Dictionary((ref?.egri ?? []).map { ($0.day, $0.pct) }, uniquingKeysWith: { $1 })
    }

    var body: some View {
        if points.count < 2 {
            Text("Çizgi, ikinci günün ölçümüyle başlar.").font(.system(size: 12)).foregroundStyle(DS.mut)
        } else {
            let base = refByDay
            let values = points.map(\.pct) + points.compactMap { base[$0.day] } + [0]
            let lo = values.min() ?? 0
            let span = max((values.max() ?? 0) - lo, 1)
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    let at: (Int, Double) -> CGPoint = { i, v in
                        CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(points.count - 1),
                                y: geo.size.height - 4 - CGFloat((v - lo) / span) * (geo.size.height - 8))
                    }
                    ZStack {
                        Path { $0.addLines([at(0, 0), at(points.count - 1, 0)]) }
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        Path { $0.addLines(points.indices.compactMap { i in base[points[i].day].map { at(i, $0) } }) }
                            .stroke(DS.mut, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        Path { $0.addLines(points.indices.map { at($0, points[$0].pct) }) }
                            .stroke(DS.lime, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                }
                .frame(height: 84)
                HStack(spacing: 14) {
                    legend(DS.lime, "Model")
                    if let ref { legend(DS.mut, ref.ad) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Model \(DS.pct(points.last?.pct)), \(ref?.ad ?? "ölçüt") \(DS.pct(ref?.getiri))")
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 14, height: 2)
            Text(text).font(.system(size: 11)).foregroundStyle(DS.mut)
        }
    }
}

/// Sunucu saati UTC, ekranda Türkiye saati.
private func karneTime(_ iso: String?) -> String? {
    guard let iso, let date = ISO8601DateFormatter().date(from: iso) else { return nil }
    let f = DateFormatter()
    f.locale = Locale(identifier: "tr_TR")
    f.timeZone = TimeZone(identifier: "Europe/Istanbul")
    f.dateFormat = "d MMM HH:mm"
    return f.string(from: date)
}
