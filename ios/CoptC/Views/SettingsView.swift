import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var push: PushManager

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "Profil", accent: "& ayarlar", subtitle: "CoptC · BIST ve kripto sinyalleri", icon: "person")

                    GlowCard(glow: DS.lime, glow2: DS.purple) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(LinearGradient(gradient: DS.spectrum, startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 62, height: 62)
                                Image(systemName: "person.fill")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.black)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Hesabım")
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .foregroundStyle(DS.ink)
                                Text("Kağıt portföy")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DS.mut)
                            }
                            Spacer()
                        }
                    }

                    HStack(spacing: 12) {
                        LimeCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "chart.bar.fill")
                                    .foregroundStyle(Color.black)
                                Text("BIST")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.black.opacity(0.7))
                                Text("Trend-20")
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.black)
                            }
                        }
                        GlowCard(glow: DS.purple, glow2: DS.green, padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "bitcoinsign")
                                    .foregroundStyle(DS.purple)
                                Text("Kripto")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DS.mut)
                                Text("Scalp 1 dk")
                                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                                    .foregroundStyle(DS.ink)
                            }
                        }
                    }

                    SectionLabel(text: "Bildirimler", trailing: pushStatus)
                    RowCard {
                        VStack(spacing: 12) {
                            pushToggle(icon: "chart.bar.fill", title: "Trend-20 işlemleri",
                                       detail: "Yeni AL/SAT sinyali, kağıtta alım/satım ve bütçe uyarısı", isOn: $push.trendOn)
                            Divider().overlay(DS.line)
                            pushToggle(icon: "arrow.up.right", title: "Yükselecek'e yeni hisse",
                                       detail: "Seans içinde listeye giren hisseler", isOn: $push.upOn)
                            Divider().overlay(DS.line)
                            pushToggle(icon: "bitcoinsign", title: "Kripto scalp uyarıları",
                                       detail: "1 dakikalık yeni AL/SAT sinyalleri", isOn: $push.cryptoOn)
                            Divider().overlay(DS.line)
                            pushToggle(icon: "bolt.fill", title: "Kripto Ajan · Kaldıraçlı",
                                       detail: "Trend-50 pozisyon açılış, kapanış ve stop", isOn: $push.agentOn)
                            Divider().overlay(DS.line)
                            pushToggle(icon: "leaf.fill", title: "Kripto Ajan · Kaldıraçsız",
                                       detail: "Kripto Trend alım ve satımları", isOn: $push.spotOn)
                        }
                    }
                    if push.status == .denied {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            menuRow(icon: "bell.slash", title: "Bildirim izni kapalı", detail: "iPhone Ayarları'ndan CoptC bildirimlerini aç")
                        }
                        .buttonStyle(.plain)
                    }

                    SectionLabel(text: "Menü")
                    NavigationLink {
                        SettingsDetailView()
                    } label: {
                        menuRow(icon: "slider.horizontal.3", title: "Ayarlar", detail: "Kaynaklar ve giriş tutarları")
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await appState.logout() }
                    } label: {
                        menuRow(icon: "arrow.clockwise", title: "Verileri yenile", detail: "Önbelleği temizle ve yeniden yükle")
                    }
                    .buttonStyle(.plain)

                    menuRow(icon: "info.circle", title: "Sürüm", detail: version, chevron: false)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var pushStatus: String {
        switch push.status {
        case .denied: return "izin yok"
        case .notDetermined: return "izin bekleniyor"
        default: return push.registered ? "açık" : (push.lastError == nil ? "bağlanıyor" : "kayıt hatası")
        }
    }

    private func pushToggle(icon: String, title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                IconBadge(systemName: icon, size: 36, tint: DS.lime)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.ink)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
            }
        }
        .tint(DS.lime)
        .onChange(of: isOn.wrappedValue) { _ in
            Task { await push.upload() }
        }
    }

    private func menuRow(icon: String, title: String, detail: String, chevron: Bool = true) -> some View {
        RowCard {
            HStack(spacing: 12) {
                IconBadge(systemName: icon, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.ink)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.mut)
                }
                Spacer()
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.mut)
                }
            }
        }
    }
}

struct SettingsDetailView: View {
    @EnvironmentObject private var appState: AppState
    @State private var low = ""
    @State private var mid = ""
    @State private var high = ""
    @State private var minProfit = ""
    @State private var saved = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                SoftCard {
                    SourcesPickerCard()
                }

                Text("Giriş tutarları")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                Text("Sembol win rate'e göre kademe seçilir.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mut)

                SoftCard {
                    VStack(alignment: .leading, spacing: 14) {
                        amountField(appState.settings?.labels.low ?? "Low", text: $low)
                        amountField(appState.settings?.labels.mid ?? "Mid", text: $mid)
                        amountField(appState.settings?.labels.high ?? "High", text: $high)
                    }
                }

                Text("Asgari kâr — tüm API")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                Text(minProfitHint)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mut)
                SoftCard {
                    amountField("Kâr eşiği (%)", text: $minProfit)
                }

                if let err = appState.coptcError {
                    Text(err).font(.footnote).foregroundStyle(Theme.red)
                }
                if saved {
                    Text("Kaydedildi").font(.footnote).foregroundStyle(Theme.lime)
                }

                Button {
                    Task { await save() }
                } label: {
                    LimeCTA(title: "Ayarları kaydet", disabled: appState.isLoading)
                }
                .disabled(appState.isLoading)
            }
            .padding(20)
        }
        .background(DSBackground())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Ayarlar")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.ink)
            }
        }
        .toolbarBackground(Theme.bg, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task {
            await appState.loadSettings()
            if let a = appState.settings?.amounts {
                low = String(a.low)
                mid = String(a.mid)
                high = String(a.high)
            }
            if let p = appState.settings?.minProfitPct {
                minProfit = String(format: "%.0f", p)
            } else if minProfit.isEmpty {
                minProfit = "56"
            }
        }
    }

    private func amountField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.mut)
            TextField("0.00", text: text)
                .keyboardType(.decimalPad)
                .padding(14)
                .background(Theme.bg)
                .foregroundStyle(Theme.ink)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func save() async {
        saved = false
        let lo = Double(low.replacingOccurrences(of: ",", with: ".")) ?? 0
        let mi = Double(mid.replacingOccurrences(of: ",", with: ".")) ?? 0
        let hi = Double(high.replacingOccurrences(of: ",", with: ".")) ?? 0
        let mp = Double(minProfit.replacingOccurrences(of: ",", with: ".")) ?? 56
        saved = await appState.saveAmounts(low: lo, mid: mi, high: hi, minProfitPct: mp)
    }

    private var minProfitHint: String {
        let pct = Double(minProfit.replacingOccurrences(of: ",", with: ".")) ?? 56
        if pct <= 0 { return "Eşik kapalı — token fiyatına bakılmaz." }
        let cap = 1.0 / (1.0 + pct / 100.0)
        return String(
            format: "Kazanınca kâr, harcananın %%%.0f altındaysa işlem açılmaz — token en fazla %.3f.",
            pct, cap
        )
    }
}
