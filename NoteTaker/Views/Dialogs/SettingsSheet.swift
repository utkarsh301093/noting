import SwiftUI

/// App settings: appearance, and where and how often the library syncs.
public struct SettingsSheet: View {
    @ObservedObject private var sync = CloudSyncManager.shared
    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                if let notice = sync.notice {
                    Section {
                        Label(notice, systemImage: "info.circle")
                        Button("Dismiss") { sync.notice = nil }
                    }
                }

                Section("Appearance") {
                    Toggle("Dark Mode", isOn: $theme.isDarkMode)
                }

                providerSection

                if sync.provider == .iCloud {
                    if sync.isICloudConfigured {
                        statusSection
                        frequencySection
                    } else {
                        notConfiguredSection
                    }
                }

                howSyncWorksSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - Sections

    private var providerSection: some View {
        Section {
            ForEach(SyncProvider.allCases) { provider in
                Button {
                    sync.provider = provider
                } label: {
                    HStack {
                        Image(systemName: icon(for: provider))
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(provider.title)
                            if let caption = caption(for: provider) {
                                Text(caption)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        if sync.provider == provider {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundColor(.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!provider.isAvailable)
                .opacity(provider.isAvailable ? 1 : 0.5)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Sync keeps your library the same on every device you use Noting on. It's off unless you turn it on, and turning it off never deletes notes from this device.")
        }
    }

    private var statusSection: some View {
        Section("Status") {
            HStack(spacing: 10) {
                statusIcon
                    .frame(width: 24)
                Text(statusText)
                    .foregroundColor(statusIsProblem ? .orange : .primary)
            }

            if let last = sync.lastSyncDate {
                LabeledContent("Last Synced") {
                    Text(last, style: .relative) + Text(" ago")
                }
            }

            if sync.pendingCount > 0 {
                LabeledContent("Waiting to Upload", value: sync.pendingCount == 1 ? "1 change" : "\(sync.pendingCount) changes")
            }

            Button {
                Task { await sync.syncNow() }
            } label: {
                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(!canSyncNow)
        }
    }

    private var frequencySection: some View {
        Section {
            Picker("Sync Frequency", selection: $sync.frequency) {
                ForEach(SyncFrequency.allCases) { frequency in
                    Text(frequency.title).tag(frequency)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Sync Frequency")
        } footer: {
            Text(frequencyFooter)
        }
    }

    private var notConfiguredSection: some View {
        Section {
            Label("iCloud sync isn't set up in this build of Noting.", systemImage: "icloud.slash")
        } footer: {
            Text("iCloud sync needs a paid Apple Developer account and an iCloud container. Set NOTING_ICLOUD_CONTAINER and CODE_SIGN_ENTITLEMENTS in Config/Signing.local.xcconfig (see Config/Signing.xcconfig), then rebuild.")
        }
    }

    private var howSyncWorksSection: some View {
        Section("How Sync Works") {
            InfoRow(icon: "doc.on.doc", title: "What syncs",
                    text: "Folders, notebooks, imported PDFs and all your handwriting, including Recently Deleted. Appearance settings stay per device.")
            InfoRow(icon: "bolt", title: "How fast",
                    text: "With Instant, a change reaches your other devices within seconds while they're online — iCloud wakes Noting even when it's in the background. The timed options check while Noting is open, and every time you open it.")
            InfoRow(icon: "ipad.and.iphone", title: "Which devices",
                    text: "Any iPad, iPhone or Mac running Noting and signed in to the same Apple Account.")
            InfoRow(icon: "arrow.triangle.merge", title: "Edits on two devices",
                    text: "If the same page was written on two devices before they synced, both sets of strokes are kept. For notebook details, the most recent change wins, and pages added on either device are kept.")
            InfoRow(icon: "lock.shield", title: "Privacy",
                    text: "Your notes go only to your own private iCloud storage — never to the developer or anyone else. Notebook details are encrypted; turn on Advanced Data Protection for end-to-end encryption of everything.")
            InfoRow(icon: "exclamationmark.triangle", title: "Limits",
                    text: "This isn't live collaboration: two people can't write on one page together. Strokes erased on one device can reappear if the same page was edited on another device before they synced.")
            InfoRow(icon: "trash", title: "Removing the iCloud copy",
                    text: "Turning sync off keeps everything on this device. To delete the iCloud copy, open the Settings app › your name › iCloud › Manage Storage › Noting.")
        }
    }

    // MARK: - Helpers

    private func icon(for provider: SyncProvider) -> String {
        switch provider {
        case .off: return "icloud.slash"
        case .iCloud: return "icloud"
        case .googleDrive: return "externaldrive.badge.icloud"
        }
    }

    private func caption(for provider: SyncProvider) -> String? {
        switch provider {
        case .off: return "Notes stay only on this device."
        case .iCloud: return "Near-instant sync across your Apple devices."
        case .googleDrive: return "Coming soon."
        }
    }

    private var statusText: String {
        switch sync.status {
        case .off: return "Off"
        case .notConfigured: return "Not set up in this build"
        case .needsAccount(let message): return message
        case .syncing: return "Syncing…"
        case .idle: return sync.pendingCount > 0 ? "Waiting to upload changes" : "Up to date"
        case .error(let message): return message
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch sync.status {
        case .syncing:
            ProgressView()
        case .idle:
            Image(systemName: "checkmark.icloud").foregroundColor(.green)
        case .needsAccount, .error:
            Image(systemName: "exclamationmark.icloud").foregroundColor(.orange)
        case .off, .notConfigured:
            Image(systemName: "icloud.slash").foregroundColor(.secondary)
        }
    }

    private var statusIsProblem: Bool {
        switch sync.status {
        case .needsAccount, .error: return true
        default: return false
        }
    }

    private var canSyncNow: Bool {
        switch sync.status {
        case .idle, .error: return true
        default: return false
        }
    }

    private var frequencyFooter: String {
        switch sync.frequency {
        case .instant:
            return "Changes upload a few seconds after you write, and changes from your other devices arrive by push, even while Noting is in the background."
        case .every5Minutes, .every15Minutes, .hourly:
            return "Noting syncs on this schedule while it's open, and whenever you open it. Use this to save battery or data."
        case .manual:
            return "Noting syncs only when you tap Sync Now. Changes are kept on this device until then."
        }
    }
}

private struct InfoRow: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
