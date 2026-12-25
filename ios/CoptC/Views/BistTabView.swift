import SwiftUI

/// BIST Ajan: Trend-20 kağıt portföyü.
struct BistTabView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var stream = PriceStream.shared

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    ScreenHeader(lead: "BIST", accent: "Ajan",
                                 subtitle: "Trend-20 · tüm BIST hisseleri · günlük kapanış · kağıt portföy",
                                 icon: "cpu", loading: appState.isLoading)
                    let main = appState.bistPaper?.applying(stream.bist)
                    let stop20 = appState.bistStop20?.applying(stream.bist)
                    if let main { BistCompareCard(main: main, stop20: stop20) }
                    BistTrendSection(feed: main, error: appState.bistPaperError, streaming: stream.connected,
                                     afterPositions: AnyView(BistStop20Card(feed: stop20, error: appState.bistStop20Error)))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(DSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await reload(silent: false) }
            .task(id: subsKey) {
                PriceStream.shared.use(owner: "bist", bases: subsKey.split(separator: ",").map(String.init))
            }
            .onDisappear { PriceStream.shared.release(owner: "bist") }
            .task {
                await reload(silent: true)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if Task.isCancelled { break }
                    await reload(silent: true)
                }
            }
        }
    }

    /// Socket'ten istenecek açık pozisyonlar ("BIST:ENERY,…").
    private var subsKey: String {
        let rows = (appState.bistPaper?.positions ?? []) + (appState.bistStop20?.positions ?? [])
        return Set(rows.map { "BIST:" + $0.symbol }).sorted().joined(separator: ",")
    }

    private func reload(silent: Bool) async {
        async let second: Void = appState.refreshBistStop20()
        await appState.refreshBistPaper(silent: silent)
        await second
    }
}
