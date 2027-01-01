import Foundation

/// 控车动作。与安卓侧「口袋车控」磁贴一一对应。
enum CarCommand: String, CaseIterable, Identifiable {
    case lock
    case unlock
    case climate
    case find

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lock: return "锁车"
        case .unlock: return "解锁"
        case .climate: return "空调"
        case .find: return "寻车"
        }
    }

    var symbol: String {
        switch self {
        case .lock: return "lock.fill"
        case .unlock: return "lock.open.fill"
        case .climate: return "snowflake"
        case .find: return "light.beacon.max.fill"
        }
    }

    var confirmText: String {
        switch self {
        case .lock: return "确定要锁车吗？"
        case .unlock: return "确定要解锁吗？"
        case .climate: return "确定要开启空调吗？"
        case .find: return "确定要让车辆鸣笛闪灯吗？"
        }
    }

    /// 危不危险只由车主判断，这里只把「解锁」标出来做二次确认。
    var needsConfirm: Bool { self == .unlock }
}

/// 中转服务回传的车况快照。字段缺省表示该品牌不支持。
struct CarSnapshot: Codable, Equatable {
    var locked: Bool?
    var battery: Int?
    var rangeKm: Int?
    var cabinTemp: Double?
    var updatedAt: String?
    var message: String?
}
