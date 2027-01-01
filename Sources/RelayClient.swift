import Foundation

/// 与云端中转服务的通信。
///
/// 约定（可自行改，服务端只要照这个来就行）：
///   GET  {base}/status      -> CarSnapshot JSON
///   POST {base}/cmd?action=lock|unlock|climate|find
///                           -> { "ok": true, "message": "已下发", "snapshot": {...} }
///
/// 云端那台常开的安卓机轮询 /pending 取走指令，交给口袋车控执行。
@MainActor
final class RelayClient: ObservableObject {

    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: Self.storageKey) }
    }
    @Published var snapshot: CarSnapshot?
    @Published var statusText: String = "未连接"
    @Published var busy = false
    @Published var log: [String] = []

    private static let storageKey = "relay.baseURL"
    private let session: URLSession
    private let decoder = JSONDecoder()

    init() {
        self.baseURL = UserDefaults.standard.string(forKey: Self.storageKey) ?? ""
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    var configured: Bool { !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: - 请求

    func refreshStatus() async {
        guard configured, let url = makeURL(path: "status", query: []) else {
            statusText = "请先在设置里填写中转地址"
            return
        }
        busy = true
        defer { busy = false }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            let (data, resp) = try await session.data(for: req)
            try validate(resp)
            let snap = try decoder.decode(CarSnapshot.self, from: data)
            snapshot = snap
            statusText = snap.message ?? "已同步 \(Self.clock())"
            appendLog("刷新成功")
        } catch {
            statusText = "刷新失败：\(friendly(error))"
            appendLog("刷新失败：\(friendly(error))")
        }
    }

    func send(_ command: CarCommand) async {
        guard configured, let url = makeURL(path: "cmd", query: [URLQueryItem(name: "action", value: command.rawValue)]) else {
            statusText = "请先在设置里填写中转地址"
            return
        }
        busy = true
        defer { busy = false }
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("{}".utf8)
            let (data, resp) = try await session.data(for: req)
            try validate(resp)
            if let result = try? decoder.decode(CmdResult.self, from: data) {
                if let snap = result.snapshot { snapshot = snap }
                statusText = result.message ?? (result.ok ? "\(command.title)已下发" : "\(command.title)失败")
            } else {
                statusText = "\(command.title)已下发 \(Self.clock())"
            }
            appendLog("\(command.title) -> \(statusText)")
            // 下发后稍等再回读一次，避免离线状态覆盖
            try? await Task.sleep(nanoseconds: 600_000_000)
            await refreshStatus()
        } catch {
            statusText = "\(command.title)失败：\(friendly(error))"
            appendLog(statusText)
        }
    }

    // MARK: - 工具

    private struct CmdResult: Codable {
        var ok: Bool
        var message: String?
        var snapshot: CarSnapshot?
    }

    private func makeURL(path: String, query: [URLQueryItem]) -> URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard var comps = URLComponents(string: trimmed + "/" + path) else { return nil }
        if !query.isEmpty { comps.queryItems = query }
        return comps.url
    }

    private func validate(_ resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "Relay", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "服务端返回 HTTP \(http.statusCode)"])
        }
    }

    private func friendly(_ error: Error) -> String {
        let ns = error as NSError
        switch ns.code {
        case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
            return "连不上中转服务"
        case NSURLErrorTimedOut:
            return "请求超时"
        case NSURLErrorNotConnectedToInternet:
            return "手机没有网络"
        default:
            return ns.localizedDescription
        }
    }

    private func appendLog(_ line: String) {
        log.insert("\(Self.clock())  \(line)", at: 0)
        if log.count > 60 { log.removeLast(log.count - 60) }
    }

    private static func clock() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }
}
