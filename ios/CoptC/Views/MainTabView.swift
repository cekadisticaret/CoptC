import SwiftUI
import UIKit

struct MainTabView: View {
    @State private var tab = 0

    init() {
        Self.styleChrome()
    }

    var body: some View {
        TabView(selection: $tab) {
            BistTabView()
                .tabItem { Label("BIST Ajan", systemImage: "cpu") }
                .tag(0)
            CryptoAgentView()
                .tabItem { Label("Kripto Ajan", systemImage: "sparkles") }
                .tag(1)
            KarneView()
                .tabItem { Label("Karne", systemImage: "chart.bar.fill") }
                .tag(4)
            CryptoGainersTabView()
                .tabItem { Label("Kripto", systemImage: "bitcoinsign.circle.fill") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Profil", systemImage: "person.fill") }
                .tag(3)
        }
        .tint(DS.lime)
        .onReceive(NotificationCenter.default.publisher(for: .coptcOpenBist)) { _ in
            tab = 0
        }
        .onReceive(NotificationCenter.default.publisher(for: .coptcOpenCrypto)) { _ in
            tab = 2
        }
        .onReceive(NotificationCenter.default.publisher(for: .coptcOpenAgent)) { _ in
            tab = 1
        }
        .task { await PushManager.shared.requestAndRegister() }
    }

    private static func styleChrome() {
        let ink = UIColor.white
        let mut = UIColor(red: 0.55, green: 0.56, blue: 0.58, alpha: 1)
        let lime = UIColor(red: 0.86, green: 1.0, blue: 0.22, alpha: 1)
        let bg = UIColor(red: 0.04, green: 0.04, blue: 0.045, alpha: 1)
        let card = UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        let black = UIColor.black

        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = bg
        bar.shadowColor = UIColor.white.withAlphaComponent(0.06)
        let item = UITabBarItemAppearance()
        item.selected.iconColor = lime
        item.selected.titleTextAttributes = [.foregroundColor: lime]
        item.normal.iconColor = mut
        item.normal.titleTextAttributes = [.foregroundColor: mut]
        bar.stackedLayoutAppearance = item
        bar.inlineLayoutAppearance = item
        bar.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
        UITabBar.appearance().unselectedItemTintColor = mut

        UISegmentedControl.appearance().selectedSegmentTintColor = lime
        UISegmentedControl.appearance().backgroundColor = card
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: black, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)],
            for: .selected
        )
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: ink],
            for: .normal
        )
    }
}
