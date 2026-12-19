import SwiftUI

/// Kripto Ajan — kripto kağıt portföy algoritması hazırlanıyor; şimdilik yer tutucu.
struct CryptoAgentView: View {
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "Kripto", accent: "Ajan",
                                 subtitle: "Kripto kağıt portföy · algoritma hazırlanıyor",
                                 icon: "sparkles")
                    GlowCard(glow: DS.purple, glow2: DS.lime) {
                        VStack(alignment: .leading, spacing: 16) {
                            IconBadge(systemName: "hourglass", size: 48, tint: DS.lime, ring: DS.lime.opacity(0.6))
                            BigNumber(value: "Yakında", size: 44)
                            Text("BIST Ajan'daki gibi: algoritma sinyal üretecek, işlemler kağıt üzerinde açılıp kapanacak, sonuçlar burada görünecek.")
                                .font(.system(size: 13))
                                .foregroundStyle(DS.mut)
                        }
                    }
                    HStack(spacing: 12) {
                        LimeCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "arrow.up.right").foregroundStyle(Color.black)
                                Text("Sinyaller")
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.black)
                                Text("AL / SAT")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.black.opacity(0.6))
                            }
                        }
                        GlowCard(glow: DS.green, glow2: DS.purple, padding: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "chart.pie.fill").foregroundStyle(DS.purple)
                                Text("Portföy")
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                    .foregroundStyle(DS.ink)
                                Text("kağıt işlem")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DS.mut)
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
        }
    }
}
