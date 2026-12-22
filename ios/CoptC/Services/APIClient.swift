import Foundation

enum APIClientError: LocalizedError {
    case invalidURL
    case unauthorized
    case server(String)
    case decode

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Geçersiz sunucu adresi"
        case .unauthorized: return "Sunucu isteği reddetti"
        case .server(let msg): return msg
        case .decode: return "Veri okunamadı"
        }
    }
}

final class APIClient {
    static let shared = APIClient()
    static let defaultBaseURL = "https://macanaliz.online/admin"
    static let cemapiBaseURL = "https://macanaliz.online/admin"

    private let session: URLSession
    private let cookieQueue = DispatchQueue(label: "tr.deadella.coptc.cookies")
    /// host → cookie adı → değer  (iOS HTTP IP çerezini bazen atıyor)
    private var hostCookies: [String: [String: String]] = [:]

    init(session: URLSession? = nil) {
        if let session = session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.httpCookieAcceptPolicy = .always
            cfg.httpShouldSetCookies = true
            cfg.httpCookieStorage = HTTPCookieStorage.shared
            cfg.timeoutIntervalForRequest = 25
            HTTPCookieStorage.shared.cookieAcceptPolicy = .always
            self.session = URLSession(configuration: cfg)
        }
    }

    func login(baseURL: String, password: String) async throws {
        _ = try await request(baseURL, path: "/api/mobile/login", method: "POST", body: ["password": password])
    }

    func logout(baseURL: String) async {
        _ = try? await request(baseURL, path: "/api/mobile/logout", method: "POST", body: [:])
        if let host = URL(string: baseURL)?.host {
            cookieQueue.sync { hostCookies[host] = [:] }
        }
    }

    func algos(baseURL: String) async throws -> AlgoFeed {
        try decode(try await request(baseURL, path: "/api/mobile/algos", method: "GET"))
    }

    func gainers(baseURL: String, side: String = "up", limit: Int = 80) async throws -> GainerFeed {
        let q = "limit=\(limit)&side=\(side.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? side)"
        return try decode(try await request(baseURL, path: "/api/mobile/gainers?\(q)", method: "GET"))
    }

    func algoDetail(baseURL: String, id: String) async throws -> AlgoCard {
        let enc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let card: AlgoCard = try decode(try await request(baseURL, path: "/api/mobile/algos/\(enc)", method: "GET"))
        return card
    }

    func cemapiLive(baseURL: String) async throws -> CemapiLive {
        let feed: CemapiLive = try decode(try await request(baseURL, path: "/api/mobile/cemapi-live", method: "GET"))
        return feed
    }

    func kasalar(baseURL: String) async throws -> KasaFeed {
        let feed: KasaFeed = try decode(try await request(baseURL, path: "/api/mobile/kasalar", method: "GET"))
        return feed
    }

    func cemananaliz(baseURL: String) async throws -> CemAnalizFeed {
        try decode(try await request(baseURL, path: "/api/mobile/cemananaliz", method: "GET"))
    }

    func polyAlgos(baseURL: String) async throws -> PolyAlgoFeed {
        try decode(try await request(baseURL, path: "/api/mobile/poly-algos", method: "GET"))
    }

    func bist(baseURL: String, side: String = "up") async throws -> BistFeed {
        let enc = side.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? side
        return try decode(try await request(
            baseURL,
            path: "/api/mobile/bist?side=\(enc)",
            method: "GET",
            timeout: 45
        ))
    }

    func bistPaper(baseURL: String) async throws -> BistPaperFeed {
        try decode(try await request(baseURL, path: "/api/mobile/bist-paper", method: "GET", timeout: 30))
    }

    func bistStop20(baseURL: String) async throws -> BistPaperFeed {
        try decode(try await request(baseURL, path: "/api/mobile/bist-paper-stop20", method: "GET", timeout: 30))
    }

    func cryptoAgent(baseURL: String) async throws -> CryptoAgentFeed {
        try decode(try await request(baseURL, path: "/api/mobile/crypto-agent", method: "GET", timeout: 30))
    }

    func cryptoGainers(baseURL: String, side: String = "up", limit: Int = 80) async throws -> CryptoGainerFeed {
        let enc = side.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? side
        return try decode(try await request(
            baseURL,
            path: "/api/mobile/crypto-gainers?side=\(enc)&limit=\(limit)",
            method: "GET"
        ))
    }

    func kasaDetail(baseURL: String, id: String) async throws -> CemapiLive {
        let enc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let feed: CemapiLive = try decode(try await request(baseURL, path: "/api/mobile/kasalar/\(enc)", method: "GET"))
        return feed
    }

    func home(baseURL: String) async throws -> HomeResponse {
        try decode(try await request(baseURL, path: "/api/mobile/home", method: "GET"))
    }

    func coupons(
        baseURL: String,
        league: String = "all",
        tab: String = "open",
        book: String = "all",
        limit: Int = 80
    ) async throws -> CouponFeed {
        let q = [
            "league=\(league.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? league)",
            "tab=\(tab.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? tab)",
            "book=\(book.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? book)",
            "limit=\(limit)",
        ].joined(separator: "&")
        return try decode(try await request(
            baseURL,
            path: "/bahis/site/api/coupons?\(q)",
            method: "GET"
        ))
    }

    func bahisLeagues(baseURL: String) async throws -> LeaguesResponse {
        try decode(try await request(baseURL, path: "/bahis/site/api/leagues", method: "GET"))
    }

    func setLive(baseURL: String, on: Bool) async throws -> LiveResponse {
        try decode(try await request(baseURL, path: "/api/mobile/live", method: "POST", body: ["on": on]))
    }

    func settings(baseURL: String) async throws -> SettingsResponse {
        try decode(try await request(baseURL, path: "/api/mobile/settings", method: "GET"))
    }

    func saveAmounts(
        baseURL: String,
        low: Double,
        mid: Double,
        high: Double,
        minProfitPct: Double? = nil
    ) async throws -> SettingsResponse {
        var body: [String: Any] = ["low": low, "mid": mid, "high": high]
        if let minProfitPct = minProfitPct { body["min_profit_pct"] = minProfitPct }
        let saved: SettingsResponse = try decode(try await request(
            baseURL,
            path: "/api/mobile/settings/amounts",
            method: "POST",
            body: body
        ))
        return saved
    }

    func mirrorBooks(baseURL: String) async throws -> MirrorBooksResponse {
        try decode(try await request(baseURL, path: "/api/mirror/books", method: "GET"))
    }

    func selectBooks(baseURL: String, books: [String]) async throws -> [String] {
        struct Sel: Decodable { let selected: [String] }
        let data = try await request(
            baseURL,
            path: "/api/mirror/select",
            method: "POST",
            body: ["books": books]
        )
        if let sel = try? JSONDecoder().decode(Sel.self, from: data) {
            return sel.selected
        }
        return books
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw APIClientError.decode }
    }

    private func request(
        _ baseURL: String,
        path: String,
        method: String,
        body: [String: Any]? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        let url = try endpoint(baseURL, path: path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpShouldHandleCookies = true
        if let timeout = timeout { req.timeoutInterval = timeout }
        applyCookies(to: &req, url: url)
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch let err as URLError where err.code == .timedOut {
            throw APIClientError.server("Sunucu yanıt vermedi — yenile")
        }
        if let http = resp as? HTTPURLResponse {
            ingestCookies(from: http, url: url)
        }
        try check(data: data, response: resp)
        return data
    }

    private func applyCookies(to req: inout URLRequest, url: URL) {
        guard let host = url.host else { return }
        var bag = cookieQueue.sync { hostCookies[host] ?? [:] }
        if let stored = HTTPCookieStorage.shared.cookies(for: url) {
            for c in stored { bag[c.name] = c.value }
        }
        guard !bag.isEmpty else { return }
        let header = bag.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        req.setValue(header, forHTTPHeaderField: "Cookie")
    }

    private func ingestCookies(from http: HTTPURLResponse, url: URL) {
        guard let host = url.host else { return }
        var incoming: [String: String] = [:]
        let parsed = HTTPCookie.cookies(
            withResponseHeaderFields: stringHeaders(http.allHeaderFields),
            for: url
        )
        for c in parsed { incoming[c.name] = c.value }
        if incoming.isEmpty, let raw = http.value(forHTTPHeaderField: "Set-Cookie") {
            for part in raw.components(separatedBy: ",") {
                let pair = part.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    incoming[kv[0].trimmingCharacters(in: .whitespaces)] =
                        kv[1].trimmingCharacters(in: .whitespaces)
                }
            }
        }
        guard !incoming.isEmpty else { return }
        cookieQueue.sync {
            var bag = hostCookies[host] ?? [:]
            incoming.forEach { bag[$0.key] = $0.value }
            hostCookies[host] = bag
        }
        for (name, value) in incoming {
            if let cookie = HTTPCookie(properties: [
                .domain: host,
                .path: "/admin/",
                .name: name,
                .value: value,
                .originURL: url,
            ]) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
    }

    private func stringHeaders(_ fields: [AnyHashable: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in fields {
            out["\(k)"] = "\(v)"
        }
        return out
    }

    private func endpoint(_ baseURL: String, path: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)\(path)") else {
            throw APIClientError.invalidURL
        }
        return url
    }

    private func check(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 {
            throw APIClientError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            if let err = try? JSONDecoder().decode(APIErrorResponse.self, from: data),
               let msg = err.error {
                throw APIClientError.server(msg)
            }
            throw APIClientError.server("HTTP \(http.statusCode)")
        }
    }
}
