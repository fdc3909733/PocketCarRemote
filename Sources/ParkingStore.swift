import Foundation

/// 停车卡片：把安卓端 `ParkingCard.java` 的录入模型搬到 iOS。
/// 字段含义与校验规则保持一致（楼层 5 / 区域 4 / 编号 8 / 备注 18，按 UTF-16 码元计）。
struct ParkingCard: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var floor: String = ""
    var zone: String = ""
    var number: String = ""
    var note: String = ""
    var parkedAt: Int64 = 0
    var remindAt: Int64 = 0

    static let maxFloor = 5
    static let maxZone = 4
    static let maxNumber = 8
    static let maxNote = 18

    var isEmpty: Bool {
        floor.isEmpty && zone.isEmpty && number.isEmpty && note.isEmpty
    }

    /// `zone-number`，缺哪个就取另一个。
    var spot: String {
        let bay: String
        if zone.isEmpty {
            bay = number
        } else if number.isEmpty {
            bay = zone
        } else {
            bay = zone + "-" + number
        }
        let label = (floor + " " + bay).trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? note : label
    }

    var display: String {
        let s = spot
        if note.isEmpty || note == s { return s }
        return s + " · " + note
    }

    func time(_ timeZone: TimeZone = .current) -> String {
        guard parkedAt > 0 else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(parkedAt) / 1000))
    }

    func elapsed(now: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> String {
        guard parkedAt > 0 else { return "—" }
        let minutes = max(0, now - parkedAt) / 60000
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    /// 与 Java 的 `String.length()` 对齐：按 UTF-16 码元裁剪。
    static func clamp(_ value: String, max: Int) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count > max else { return trimmed }
        var result = ""
        var count = 0
        for ch in trimmed {
            count += ch.utf16.count
            if count > max { break }
            result.append(ch)
        }
        return result
    }
}

/// 本地存储，等价于安卓 `ParkingCard.prefs/read/save`。
final class ParkingStore: ObservableObject {
    @Published var cards: [ParkingCard] = []

    private let storageKey = "parking.cards.v1"

    init() { load() }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([ParkingCard].self, from: data) else {
            cards = []
            return
        }
        cards = decoded.sorted { $0.parkedAt > $1.parkedAt }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cards) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func upsert(_ card: ParkingCard) {
        if let idx = cards.firstIndex(where: { $0.id == card.id }) {
            cards[idx] = card
        } else {
            cards.insert(card, at: 0)
        }
        cards.sort { $0.parkedAt > $1.parkedAt }
        persist()
    }

    func remove(_ card: ParkingCard) {
        cards.removeAll { $0.id == card.id }
        persist()
    }
}
