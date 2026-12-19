import SwiftUI

/// Yeni görsel dil: koyu zemin, zeytin/lime ışık, yeşil→lime→mor geçişli kartlar.
enum DS {
    static let bg = Color(red: 0.055, green: 0.058, blue: 0.050)
    static let card = Color(red: 0.105, green: 0.108, blue: 0.098)
    static let cardHi = Color(red: 0.150, green: 0.155, blue: 0.140)
    static let olive = Color(red: 0.42, green: 0.48, blue: 0.16)
    static let lime = Color(red: 0.86, green: 1.0, blue: 0.22)
    static let green = Color(red: 0.22, green: 0.95, blue: 0.42)
    static let purple = Color(red: 0.86, green: 0.55, blue: 1.0)
    static let red = Color(red: 1.0, green: 0.33, blue: 0.36)
    static let ink = Color.white
    static let mut = Color(red: 0.60, green: 0.62, blue: 0.58)
    static let line = Color.white.opacity(0.07)
    static let radius: CGFloat = 28

    static let spectrum = Gradient(colors: [green, lime, purple])
    static let warm = Gradient(colors: [green, lime])

    static func pnl(_ v: Double?) -> Color {
        guard let v else { return mut }
        if v > 0 { return lime }
        if v < 0 { return red }
        return mut
    }

    static func pct(_ v: Double?, digits: Int = 2) -> String {
        guard let v else { return "—" }
        return String(format: "%@%.\(digits)f%%", v >= 0 ? "+" : "", v)
    }

    static func num(_ v: Double?, digits: Int = 2) -> String {
        guard let v else { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "tr_TR")
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.\(digits)f", v)
    }
}

/// Ekran zemini: koyu, üstte zeytin ışık.
struct DSBackground: View {
    var glow: Color = DS.olive

    var body: some View {
        ZStack {
            DS.bg
            RadialGradient(colors: [glow.opacity(0.55), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [DS.purple.opacity(0.10), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
        }
        .ignoresSafeArea()
    }
}

/// Işıklı kart: koyu dolgu + köşeden renk ışığı + ince çerçeve.
struct GlowCard<Content: View>: View {
    var glow: Color = DS.green
    var glow2: Color = DS.purple
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    DS.card
                    RadialGradient(colors: [glow.opacity(0.28), .clear], center: .bottomLeading, startRadius: 4, endRadius: 260)
                    RadialGradient(colors: [glow2.opacity(0.16), .clear], center: .topTrailing, startRadius: 4, endRadius: 220)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DS.radius, style: .continuous)
                    .stroke(DS.line, lineWidth: 1)
            }
    }
}

/// Düz lime kart (ikinci tasarımdaki "Outcome" kartı).
struct LimeCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [DS.lime, Color(red: 0.62, green: 0.78, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
    }
}

/// Yuvarlak ikon rozeti.
struct IconBadge: View {
    let systemName: String
    var size: CGFloat = 40
    var tint: Color = DS.ink
    var ring: Color = DS.line

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.black.opacity(0.35)))
            .overlay(Circle().stroke(ring, lineWidth: 1))
    }
}

/// Sembol avatarı (hisse/coin baş harfleri).
struct SymbolAvatar: View {
    let text: String
    var size: CGFloat = 42
    var tint: Color = DS.lime

    var body: some View {
        Text(String(text.prefix(3)))
            .font(.system(size: size * 0.28, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.black)
            .frame(width: size, height: size)
            .background(
                Circle().fill(
                    LinearGradient(colors: [tint, tint.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            )
    }
}

/// Kart başlığı: rozet + başlık + sağda isteğe bağlı metin.
struct CardTitle: View {
    let icon: String
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, size: 38)
            Text(title)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(DS.ink)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.mut)
            }
        }
    }
}

/// İri, ince rakam + üstte küçük birim.
struct BigNumber: View {
    let value: String
    var unit: String? = nil
    var size: CGFloat = 46
    var color: Color = DS.ink

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            Text(value)
                .font(.system(size: size, weight: .light, design: .rounded))
                .foregroundStyle(color)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            if let unit {
                Text(unit)
                    .font(.system(size: size * 0.36, weight: .regular, design: .rounded))
                    .foregroundStyle(color)
                    .padding(.top, size * 0.08)
            }
        }
    }
}

/// Lime "hap" sekme seçici.
struct PillTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button {
                    selection = item
                } label: {
                    Text(title(item))
                        .font(.system(size: 13, weight: on ? .bold : .medium))
                        .foregroundStyle(on ? Color.black : DS.mut)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Capsule().fill(on ? DS.lime : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(DS.card))
        .overlay(Capsule().stroke(DS.line, lineWidth: 1))
    }
}

/// Küçük durum rozeti (AL / SAT / BEKLE).
struct SignalPill: View {
    let text: String
    let color: Color
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(filled ? Color.black : color)
            .background(Capsule().fill(filled ? color : color.opacity(0.15)))
    }
}

/// Gradient halka grafik (ilk tasarımdaki "Total Invoices").
struct GradientRing: View {
    let progress: Double
    var lineWidth: CGFloat = 18
    var center: String
    var caption: String? = nil

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(
                    AngularGradient(gradient: DS.spectrum, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(progress, 0.05))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(center)
                    .font(.system(size: 30, weight: .light, design: .rounded))
                    .foregroundStyle(DS.ink)
                if let caption {
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
            }
        }
    }
}

/// Gradient çubuk grafik (ilk tasarımdaki "Business valuation").
struct GradientBars: View {
    struct Bar: Identifiable {
        let id: String
        let label: String
        let value: Double
    }

    let bars: [Bar]
    var height: CGFloat = 170

    private var maxAbs: Double { max(bars.map { abs($0.value) }.max() ?? 1, 0.0001) }

    private func colors(_ i: Int, negative: Bool) -> [Color] {
        if negative { return [DS.red.opacity(0.9), DS.red.opacity(0.45)] }
        let palette: [Color] = [DS.green, Color(red: 0.55, green: 0.98, blue: 0.30), DS.lime, Color(red: 0.95, green: 0.75, blue: 0.75), DS.purple]
        let c = palette[min(i * palette.count / max(bars.count, 1), palette.count - 1)]
        return [c, c.opacity(0.55)]
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(bars.enumerated()), id: \.element.id) { i, b in
                VStack(spacing: 6) {
                    Text(DS.pct(b.value, digits: 1))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(DS.pnl(b.value))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Color.white.opacity(0.06))
                        Capsule()
                            .fill(LinearGradient(colors: colors(i, negative: b.value < 0), startPoint: .top, endPoint: .bottom))
                            .frame(height: max(18, (height - 40) * abs(b.value) / maxAbs))
                    }
                    .frame(height: height - 40)
                    Text(b.label)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(DS.mut)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
    }
}

/// Yatay ilerleme çubuğu (gradient).
struct GradientMeter: View {
    let progress: Double
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(LinearGradient(gradient: DS.spectrum, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, geo.size.width * max(0, min(progress, 1))))
            }
        }
        .frame(height: height)
    }
}

/// Ekran başlığı: iki renkli büyük başlık + alt satır + sağda ikon.
struct ScreenHeader: View {
    let lead: String
    let accent: String
    var subtitle: String? = nil
    var icon: String = "bell"
    var loading: Bool = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                (Text(lead + " ").foregroundColor(DS.ink) + Text(accent).foregroundColor(DS.lime))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                        .lineLimit(2)
                }
            }
            Spacer()
            if loading {
                ProgressView().tint(DS.lime).frame(width: 44, height: 44)
            } else {
                IconBadge(systemName: icon, size: 44)
            }
        }
    }
}

/// Arama kutusu kabuğu (TextField dışarıdan verilir — iOS'a özgü değiştiriciler orada).
struct SearchShell<Field: View>: View {
    @ViewBuilder var field: Field

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(DS.mut)
            field
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Capsule().fill(DS.card))
        .overlay(Capsule().stroke(DS.line, lineWidth: 1))
    }
}

/// Liste satırı kabı ("Transaction history" düzeni).
struct RowCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(DS.line, lineWidth: 1))
    }
}

struct SectionLabel: View {
    let text: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.ink)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.mut)
            }
        }
        .padding(.top, 6)
    }
}
