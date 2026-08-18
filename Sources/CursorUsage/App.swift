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
            MenuBarLabelView(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var store: UsageStore
    @AppStorage(AppSettings.menuBarDisplayStyleKey) private var displayStyle = MenuBarDisplayStyle.percent.rawValue

    var body: some View {
        if displayStyle == MenuBarDisplayStyle.icon.rawValue {
            if let image = renderedIconImage {
                Image(nsImage: image)
            } else if store.menuBarShowsError {
                Image(systemName: "exclamationmark.circle")
            } else if store.isLoading {
                Image(systemName: "circle.dashed")
            } else {
                Image(systemName: "circle")
            }
        } else {
            Text(store.menuBarLabel)
                .monospacedDigit()
                .foregroundStyle(store.menuBarPercent == nil ? .primary : store.statusColor)
        }
    }

    private var renderedIconImage: NSImage? {
        guard !store.menuBarShowsError, !store.isLoading else { return nil }

        let content = MenuBarRingGauge(fraction: store.menuBarFillFraction)

        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = true
        return image
    }
}

private struct PieSlice: Shape {
    var fraction: Double

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(fraction, 0), 1)
        guard clamped > 0 else { return Path() }

        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        path.move(to: center)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * clamped),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

private struct MenuBarRingGauge: View {
    private static let size: CGFloat = 16

    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.2))

            if fraction > 0 {
                PieSlice(fraction: fraction)
                    .fill(Color.black)
            }
        }
        .frame(width: Self.size, height: Self.size)
    }
}

private struct UsageMeterView: View {
    let title: String
    let percent: Double
    let color: Color
    var detailText: String?
    var allowOver100: Bool = false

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
                    .frame(width: 44, alignment: .trailing)
            }

            if let detailText {
                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if allowOver100, percent > 100 {
                Text("Over budget for this period")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct MenuContentView: View {
    @ObservedObject var store: UsageStore
    @AppStorage(AppSettings.menuBarDisplayStyleKey) private var displayStyle = MenuBarDisplayStyle.percent.rawValue
    @State private var showSettings = false
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchAtLoginError: String?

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
            settingsSection
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 280)
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Settings")
                    .font(.caption.weight(.medium))
                Spacer()
                Button {
                    showSettings.toggle()
                } label: {
                    Image(systemName: showSettings ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.borderless)
            }

            if showSettings {
                Toggle("Open at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in
                        do {
                            try LaunchAtLogin.setEnabled(enabled)
                            launchAtLogin = LaunchAtLogin.isEnabled
                            launchAtLoginError = nil
                        } catch {
                            launchAtLogin = LaunchAtLogin.isEnabled
                            launchAtLoginError = error.localizedDescription
                        }
                    }
                ))
                .font(.caption)

                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Picker("Menu bar", selection: $displayStyle) {
                    ForEach(MenuBarDisplayStyle.allCases) { style in
                        Text(style.title).tag(style.rawValue)
                    }
                }
                .font(.caption)

                Picker("Refresh", selection: Binding(
                    get: { store.currentRefreshInterval },
                    set: { store.setRefreshInterval($0) }
                )) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .font(.caption)
            }
        }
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
                title: store.periodMeterTitle,
                percent: percent,
                color: store.statusColor,
                detailText: store.periodDetailText,
                allowOver100: store.selectedPeriod != .monthly
            )
        } else if store.isLoading {
            Text("Loading usage…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if store.selectedPeriod == .monthly {
            monthlyBreakdownSection
        }

        if let periodError = store.periodErrorMessage, store.selectedPeriod != .monthly {
            Text(periodError)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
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
        if let autoUsed = store.autoPercentUsed {
            UsageMeterView(
                title: "Auto / Composer",
                percent: autoUsed,
                color: UsageStore.statusColor(for: autoUsed)
            )
        }

        if let apiUsed = store.apiPercentUsed {
            UsageMeterView(
                title: "API",
                percent: apiUsed,
                color: UsageStore.statusColor(for: apiUsed)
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
