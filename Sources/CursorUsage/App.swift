import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct CursorUsageApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = UsageStore()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(store: store)
        } label: {
            Text(store.menuBarLabel)
                .monospacedDigit()
                .foregroundStyle(store.menuBarPercent == nil ? .primary : store.statusColor)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct UsageMeterView: View {
    let title: String
    let percent: Double
    let color: Color
    var detailText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .frame(width: 96, alignment: .leading)
                    .lineLimit(1)

                ProgressView(value: min(max(percent / 100.0, 0), 1))
                    .tint(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: 6)

                Text(UsageStore.formatPercent(percent))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(color)
                    .frame(width: 30, alignment: .trailing)
            }

            if let detailText {
                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

private struct MenuContentView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            periodPicker
            Divider()

            if let errorMessage = store.errorMessage, store.summary == nil {
                Text(errorMessage)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                usageSection
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 280)
    }

    private var periodPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Period", selection: Binding(
                get: { store.selectedPeriod },
                set: { store.selectPeriod($0) }
            )) {
                ForEach(UsagePeriod.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(store.periodRangeText)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Cursor Usage")
                    .font(.headline)
                Spacer()
                Text(store.planDisplayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(store.billingCycleText)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let daysUntilReset = store.daysUntilReset {
                Text("Resets in \(daysUntilReset) day\(daysUntilReset == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var usageSection: some View {
        if let percent = store.menuBarPercent {
            UsageMeterView(
                title: store.remainingMeterTitle,
                percent: percent,
                color: store.statusColor,
                detailText: store.remainingAllowanceDetailText
            )
        }

        if store.selectedPeriod == .monthly {
            monthlyBreakdownSection
        }

        if let errorMessage = store.errorMessage {
            Text(errorMessage)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var monthlyBreakdownSection: some View {
        if let autoRemaining = store.autoPercentRemaining {
            UsageMeterView(
                title: "Auto / Composer",
                percent: autoRemaining,
                color: UsageStore.remainingStatusColor(for: autoRemaining)
            )
        }

        if let apiRemaining = store.apiPercentRemaining {
            UsageMeterView(
                title: "API",
                percent: apiRemaining,
                color: UsageStore.remainingStatusColor(for: apiRemaining)
            )
        }

        if store.onDemandEnabled {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("On-demand spend")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if let limit = store.onDemandLimitCents {
                        Text("\(UsageStore.formatDollars(cents: store.onDemandUsedCents)) / \(UsageStore.formatDollars(cents: limit))")
                            .monospacedDigit()
                    } else {
                        Text(UsageStore.formatDollars(cents: store.onDemandUsedCents))
                            .monospacedDigit()
                    }
                }

                if let remaining = store.onDemandRemainingCents {
                    HStack {
                        Text("Remaining")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(UsageStore.formatDollars(cents: remaining))
                            .monospacedDigit()
                            .foregroundStyle(remaining == 0 ? .red : .primary)
                    }
                    .font(.caption)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("Updated \(store.lastUpdatedText)")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Dashboard") {
                if let url = URL(string: "https://cursor.com/dashboard/usage") {
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Refresh") {
                Task { await store.refresh() }
            }
            .disabled(store.isLoading)

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
