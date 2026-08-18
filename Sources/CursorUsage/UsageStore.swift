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
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private var refreshTimer: Timer?

    init() {
        startAutoRefresh()
        Task { await refresh() }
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
        }
    }

    func selectPeriod(_ period: UsagePeriod) {
        selectedPeriod = period
    }

    var periodRangeText: String {
        guard let remaining = totalPercentRemaining else { return billingCycleText }
        switch selectedPeriod {
        case .monthly:
            return billingCycleText
        case .weekly:
            if let pacing = weeklyPacingPercent {
                return "\(Self.formatPercent(remaining)) left · \(Self.formatPercent(pacing)) pacing for next \(min(7, daysRemainingInCycle)) day\(min(7, daysRemainingInCycle) == 1 ? "" : "s")"
            }
            return billingCycleText
        case .daily:
            if let pacing = dailyPacingPercent {
                return "\(Self.formatPercent(remaining)) left · \(Self.formatPercent(pacing)) avg per day"
            }
            return billingCycleText
        }
    }

    private var calendar: Calendar { .current }

    var menuBarPercent: Double? {
        totalPercentRemaining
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
        Self.remainingStatusColor(for: menuBarPercent)
    }

    var remainingMeterTitle: String {
        switch selectedPeriod {
        case .monthly: "Monthly remaining"
        case .weekly: "Weekly remaining"
        case .daily: "Daily allowance"
        }
    }

    var remainingAllowanceDetailText: String? {
        guard let remaining = totalPercentRemaining else { return nil }
        let days = daysRemainingInCycle
        let daysLeft = Double(days)

        switch selectedPeriod {
        case .monthly:
            if let credits = remainingCreditsCents, let limit = limitCreditsCents {
                return "\(Self.formatDollars(cents: credits)) left of \(Self.formatDollars(cents: limit)) · \(days) day\(days == 1 ? "" : "s") left"
            }
            return "\(Self.formatPercent(remaining)) of monthly quota left · \(days) day\(days == 1 ? "" : "s") left"
        case .weekly:
            let windowDays = min(7.0, daysLeft)
            let weeklyBudget = remaining * windowDays / daysLeft
            return "\(Self.formatPercent(remaining)) left total · \(Self.formatPercent(weeklyBudget)) if spread over next \(Int(windowDays)) day\(windowDays == 1 ? "" : "s")"
        case .daily:
            let dailyBudget = remaining / daysLeft
            return "\(Self.formatPercent(remaining)) left total · \(Self.formatPercent(dailyBudget)) avg per remaining day"
        }
    }

    /// Share of monthly quota still unused, spread evenly across remaining days in the cycle.
    var dailyPacingPercent: Double? {
        guard let remaining = totalPercentRemaining else { return nil }
        return remaining / Double(daysRemainingInCycle)
    }

    /// Share of monthly quota still unused, spread evenly across the next week (or days left).
    var weeklyPacingPercent: Double? {
        guard let remaining = totalPercentRemaining else { return nil }
        let daysLeft = Double(daysRemainingInCycle)
        let windowDays = min(7.0, daysLeft)
        return remaining * windowDays / daysLeft
    }

    var totalPercentRemaining: Double? {
        if let remaining = remainingCreditsCents,
           let limit = limitCreditsCents,
           limit > 0
        {
            return Double(remaining) / Double(limit) * 100.0
        }
        guard let used = totalPercentUsed else { return nil }
        return max(100 - used, 0)
    }

    var daysRemainingInCycle: Int {
        guard let end = billingCycleEndDate else { return 1 }
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfEnd = calendar.startOfDay(for: end)
        guard startOfEnd >= startOfToday else { return 1 }
        let days = calendar.dateComponents([.day], from: startOfToday, to: startOfEnd).day ?? 0
        return max(days, 1)
    }

    var autoPercentRemaining: Double? {
        guard let used = autoPercentUsed else { return nil }
        return max(100 - used, 0)
    }

    var apiPercentRemaining: Double? {
        guard let used = apiPercentUsed else { return nil }
        return max(100 - used, 0)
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

    var remainingCreditsCents: Int? {
        if let remaining = summary?.individualUsage?.plan?.remaining {
            return remaining
        }
        guard let limit = limitCreditsCents, let used = usedCreditsCents else { return nil }
        return max(limit - used, 0)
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
        if usedPercent >= 90 { return .red }
        if usedPercent >= 70 { return .yellow }
        return .green
    }

    static func remainingStatusColor(for remainingPercent: Double?) -> Color {
        guard let remainingPercent else { return .secondary }
        if remainingPercent <= 10 { return .red }
        if remainingPercent <= 30 { return .yellow }
        return .green
    }

    static func formatDollars(cents: Int) -> String {
        let dollars = Double(cents) / 100.0
        return currencyFormatter.string(from: NSNumber(value: dollars)) ?? String(format: "$%.2f", dollars)
    }

    static func formatPercent(_ value: Double) -> String {
        if value < 10 {
            return String(format: "%.1f%%", value)
        }
        return "\(Int(value.rounded()))%"
    }

    private func startAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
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
