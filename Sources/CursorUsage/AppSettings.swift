import Foundation

enum MenuBarDisplayStyle: String, CaseIterable, Identifiable {
    case percent
    case icon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .percent: "Percentage"
        case .icon: "Filled icon"
        }
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case oneMinute = 60
    case fiveMinutes = 300
    case tenMinutes = 600
    case fifteenMinutes = 900
    case thirtyMinutes = 1800

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .oneMinute: "1 minute"
        case .fiveMinutes: "5 minutes"
        case .tenMinutes: "10 minutes"
        case .fifteenMinutes: "15 minutes"
        case .thirtyMinutes: "30 minutes"
        }
    }
}

enum AppSettings {
    static let menuBarDisplayStyleKey = "menuBarDisplayStyle"
    static let refreshIntervalSecondsKey = "refreshIntervalSeconds"
    static let defaultRefreshInterval = RefreshInterval.fiveMinutes.rawValue
}
