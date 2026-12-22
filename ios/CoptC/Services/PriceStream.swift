import Foundation

/// Anlık kripto fiyatı: sunucudaki coptc-price-ws (Binance mark fiyatı, saniyede bir) WebSocket akışı.
/// Ekranlar `use(owner:bases:)` ile hangi coinleri istediğini söyler, kapanınca `release(owner:)`.
@MainActor
final class PriceStream: ObservableObject {
    static let shared = PriceStream()
    static let url = URL(string: "wss://macanaliz.online/coptc-ws/")!

    @Published private(set) var prices: [String: Double] = [:]
    /// BIST fiyatlarının borsa zamanı (unix sn), anahtar "BIST:ENERY".
    @Published private(set) var times: [String: Double] = [:]
    @Published private(set) var connected = false
    @Published private(set) var lastTick: Date?

    private var owners: [String: Set<String>] = [:]
    private var task: URLSessionWebSocketTask?
    private var retry: Double = 1
    private var generation = 0

    /// Binance sembolünden (BTCUSDT, 1000PEPEUSDT) base adı ve birim çarpanı.
    nonisolated static func base(of symbol: String) -> (String, Double) {
        var b = symbol.uppercased()
        if b.hasSuffix("USDT") { b = String(b.dropLast(4)) }
        if b.hasPrefix("1000000") { return (String(b.dropFirst(7)), 1_000_000) }
        if b.hasPrefix("1000") { return (String(b.dropFirst(4)), 1000) }
        return (b, 1)
    }

    /// Sembolün kendi biriminde anlık fiyat (1000PEPE için ×1000).
    func live(symbol: String) -> Double? {
        let (b, k) = Self.base(of: symbol)
        return prices[b].map { $0 * k }
    }

    func live(base: String) -> Double? { prices[base.uppercased()] }

    /// BIST hissesinin akıştaki fiyatı ve fiyatın borsadaki zamanı.
    func bist(_ symbol: String) -> (price: Double, time: Date)? {
        let k = "BIST:" + symbol.uppercased()
        guard let p = prices[k], let t = times[k] else { return nil }
        return (p, Date(timeIntervalSince1970: t))
    }

    func use(owner: String, bases: [String]) {
        owners[owner] = Set(bases.map { $0.uppercased() }.filter { !$0.isEmpty })
        if task == nil { connect() } else { sendSubs() }
    }

    func release(owner: String) {
        owners[owner] = nil
        if owners.values.allSatisfy({ $0.isEmpty }) { disconnect() } else { sendSubs() }
    }

    private var allSubs: [String] { Array(owners.values.reduce(into: Set<String>()) { $0.formUnion($1) }).sorted() }

    private func connect() {
        guard !allSubs.isEmpty else { return }
        generation += 1
        let gen = generation
        let t = URLSession.shared.webSocketTask(with: Self.url)
        task = t
        t.resume()
        sendSubs()
        receive(t, gen: gen)
    }

    private func disconnect() {
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
    }

    private func sendSubs() {
        guard let t = task,
              let data = try? JSONSerialization.data(withJSONObject: ["sub": allSubs]),
              let s = String(data: data, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }

    private func receive(_ t: URLSessionWebSocketTask, gen: Int) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.generation else { return }
                switch result {
                case .success(let msg):
                    var data: Data?
                    switch msg {
                    case .string(let s): data = s.data(using: .utf8)
                    case .data(let d): data = d
                    @unknown default: data = nil
                    }
                    if let data,
                       let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let p = j["p"] as? [String: Any] {
                        var next = self.prices
                        for (k, v) in p {
                            if let d = v as? Double { next[k] = d } else if let n = v as? NSNumber { next[k] = n.doubleValue }
                        }
                        self.prices = next
                        if let bt = j["bt"] as? [String: Any] {
                            for (k, v) in bt { if let n = v as? NSNumber { self.times[k] = n.doubleValue } }
                        }
                        self.lastTick = Date()
                        self.connected = true
                        self.retry = 1
                    }
                    self.receive(t, gen: gen)
                case .failure:
                    self.connected = false
                    self.task = nil
                    let wait = self.retry
                    self.retry = min(self.retry * 2, 30)
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                    if gen == self.generation, self.task == nil { self.connect() }
                }
            }
        }
    }
}

/// "Canlı" rozeti: akış bağlıyken yeşil nokta.
import SwiftUI

struct LiveDot: View {
    @ObservedObject var stream = PriceStream.shared

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(stream.connected ? DS.lime : DS.mut)
                .frame(width: 7, height: 7)
            Text(stream.connected ? "CANLI" : "bağlanıyor")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(stream.connected ? DS.lime : DS.mut)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(DS.card))
        .overlay(Capsule().stroke(DS.line, lineWidth: 1))
    }
}
