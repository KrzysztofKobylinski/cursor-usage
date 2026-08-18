import Foundation
import SwiftUI

enum UsagePeriod: String, CaseIterable, Identifiable {
    case monthly
    case weekly
    case daily

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monthly: "Monthly"
        case .weekly: "Weekly"
        case .daily: "Daily"
        }
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published var selectedPeriod: UsagePeriod = .monthly
    @Published private(set) var summary: UsageSummary?
    @Published private(set) var dailySpendCents: Int?
    @Published private(set) var weeklySpendCents: Int?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var periodErrorMessage: String?

    private var refreshTimer: Timer?
    private(set) var refreshIntervalSeconds: Int

    init() {
        let saved = UserDefaults.standard.integer(forKey: AppSettings.refreshIntervalSecondsKey)
        refreshIntervalSeconds = saved > 0 ? saved : AppSettings.defaultRefreshInterval
        startAutoRefresh()
        Task { await refresh() }
    }

    func setRefreshInterval(_ interval: RefreshInterval) {
        refreshIntervalSeconds = interval.rawValue
        UserDefaults.standard.set(interval.rawValue, forKey: AppSettings.refreshIntervalSecondsKey)
        startAutoRefresh()
    }

    func refresh() async {
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            summary = try await CursorAPI.fetchUsageSummary()
            lastUpdated = Date()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        await refreshPeriodSpend()
    }

    func selectPeriod(_ period: UsagePeriod) {
        selectedPeriod = period
    }

    private func refreshPeriodSpend() async {
        guard let dailyRange = periodWindow(for: .daily),
              let weeklyRange = periodWindow(for: .weekly)
        else {
            dailySpendCents = nil
            weeklySpendCents = nil
            return
        }

        do {
            async let daily = CursorAPI.fetchSpendCents(from: dailyRange.start, to: dailyRange.end)
            async let weekly = CursorAPI.fetchSpendCents(from: weeklyRange.start, to: weeklyRange.end)
            dailySpendCents = try await daily
            weeklySpendCents = try await weekly
            periodErrorMessage = nil
        } catch {
            dailySpendCents = nil
            weeklySpendCents = nil
            periodErrorMessage = error.localizedDescription
        }
    }

    private var calendar: Calendar { .current }

    var menuBarFillFraction: Double {
        guard let percent = menuBarPercent else { return 0 }
        return min(max(percent / 100.0, 0), 1)
    }

    var menuBarShowsError: Bool {
        errorMessage != nil && summary == nil
    }

    var menuBarPercent: Double? {
        periodUsedPercent
    }

    var currentRefreshInterval: RefreshInterval {
        RefreshInterval(rawValue: refreshIntervalSeconds) ?? .fiveMinutes
    }

    var menuBarLabel: String {
        if errorMessage != nil, summary == nil {
            return "!"
        }
        if let percent = menuBarPercent {
            return Self.formatPercent(percent)
        }
        if isLoading {
            return "…"
        }
        return "!"
    }

    var statusColor: Color {
        Self.statusColor(for: menuBarPercent)
    }

    var periodUsedPercent: Double? {
        guard let budgetCents = periodBudgetCents, budgetCents > 0 else { return nil }

        switch selectedPeriod {
        case .monthly:
            return totalPercentUsed
        case .daily:
            guard let spend = dailySpendCents else { return nil }
            return Double(spend) / Double(budgetCents) * 100.0
        case .weekly:
            guard let spend = weeklySpendCents else { return nil }
            return Double(spend) / Double(budgetCents) * 100.0
        }
    }

    var periodBudgetCents: Int? {
        guard let limit = limitCreditsCents else { return nil }
        let days = totalDaysInCycle

        switch selectedPeriod {
        case .monthly:
            return limit
        case .daily:
            return max(limit / days, 1)
        case .weekly:
            return max(limit * 7 / days, 1)
        }
    }

    var periodSpendCents: Int? {
        switch selectedPeriod {
        case .monthly:
            return usedCreditsCents
        case .daily:
            return dailySpendCents
        case .weekly:
            return weeklySpendCents
        }
    }

    var periodMeterTitle: String {
        switch selectedPeriod {
        case .monthly: "Monthly used"
        case .weekly: "Weekly used"
        case .daily: "Daily used"
        }
    }

    var periodRangeText: String {
        switch selectedPeriod {
        case .monthly:
            return billingCycleText
        case .weekly:
            return "Last 7 days vs even weekly budget"
        case .daily:
            return "Today vs even daily budget"
        }
    }

    var periodDetailText: String? {
        guard let spend = periodSpendCents,
              let budget = periodBudgetCents,
              let used = periodUsedPercent
        else { return nil }

        var text = "\(Self.formatDollars(cents: spend)) of \(Self.formatDollars(cents: budget)) budget"
        if used > 100 {
            text += " · \(Self.formatPercent(used - 100)) over pace"
        }
        return text
    }

    var totalDaysInCycle: Int {
        guard let start = billingCycleStartDate, let end = billingCycleEndDate else { return 30 }
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        let days = calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 30
        return max(days, 1)
    }

    func periodWindow(for period: UsagePeriod) -> (start: Date, end: Date)? {
        let now = Date()
        guard let cycleStart = billingCycleStartDate else { return nil }

        switch period {
        case .monthly:
            guard let end = billingCycleEndDate else { return nil }
            return (cycleStart, min(now, end))
        case .weekly:
            let weekStart = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
            return (max(weekStart, cycleStart), now)
        case .daily:
            let dayStart = calendar.startOfDay(for: now)
            return (max(dayStart, cycleStart), now)
        }
    }

    var planDisplayName: String {
        summary?.membershipType?.capitalized ?? "Unknown"
    }

    var totalPercentUsed: Double? {
        summary?.individualUsage?.plan?.totalPercentUsed
    }

    var autoPercentUsed: Double? {
        summary?.individualUsage?.plan?.autoPercentUsed
    }

    var apiPercentUsed: Double? {
        summary?.individualUsage?.plan?.apiPercentUsed
    }

    var usedCreditsCents: Int? {
        summary?.individualUsage?.plan?.breakdown?.total
            ?? summary?.individualUsage?.plan?.used
    }

    var limitCreditsCents: Int? {
        guard let used = usedCreditsCents,
              let percent = totalPercentUsed,
              percent > 0
        else {
            return summary?.individualUsage?.plan?.limit
        }
        return Int((Double(used) / (percent / 100.0)).rounded())
    }

    var onDemandEnabled: Bool {
        summary?.individualUsage?.onDemand?.enabled ?? false
    }

    var onDemandUsedCents: Int {
        summary?.individualUsage?.onDemand?.used ?? 0
    }

    var onDemandLimitCents: Int? {
        summary?.individualUsage?.onDemand?.limit
    }

    var onDemandRemainingCents: Int? {
        summary?.individualUsage?.onDemand?.remaining
    }

    var billingCycleStartDate: Date? {
        guard let start = summary?.billingCycleStart else { return nil }
        return Self.parseDate(start)
    }

    var billingCycleEndDate: Date? {
        guard let end = summary?.billingCycleEnd else { return nil }
        return Self.parseDate(end)
    }

    var daysUntilReset: Int? {
        guard let billingCycleEndDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: billingCycleEndDate).day ?? 0
        return max(days, 0)
    }

    var billingCycleText: String {
        guard let start = billingCycleStartDate, let end = billingCycleEndDate else {
            return "Billing cycle unavailable"
        }
        let formatter = Self.shortDateFormatter
        return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
    }

    var lastUpdatedText: String {
        guard let lastUpdated else { return "Never" }
        return Self.timeFormatter.string(from: lastUpdated)
    }

    static func statusColor(for usedPercent: Double?) -> Color {
        guard let usedPercent else { return .secondary }
        if usedPercent >= 100 { return .red }
        if usedPercent >= 90 { return .red }
        if usedPercent >= 70 { return .yellow }
        return .green
    }

    static func formatDollars(cents: Int) -> String {
        let dollars = Double(cents) / 100.0
        return currencyFormatter.string(from: NSNumber(value: dollars)) ?? String(format: "$%.2f", dollars)
    }

    static func formatPercent(_ value: Double) -> String {
        if value < 10 || value > 100 {
            return String(format: "%.1f%%", value)
        }
        return "\(Int(value.rounded()))%"
    }

    private func startAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(refreshIntervalSeconds), repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refresh()
            }
        }
    }

    private static func parseDate(_ value: String) -> Date? {
        if let date = iso8601FormatterWithFractional.date(from: value) {
            return date
        }
        return iso8601Formatter.date(from: value)
    }

    private static let iso8601FormatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let currencyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 2
        return formatter
    }()
}
