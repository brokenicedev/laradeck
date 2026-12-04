import AppKit
import DeckDesign
import DeckLocalization
import SwiftUI
import UserNotifications

/// Settings → General: language (AgentDeck-style pills), launch options, updates, notifications.
struct GeneralSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        @Bindable var notificationManager = appState.notificationManager
        @Bindable var databaseManager = appState.databaseManager

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SectionCard(tr("General")) {
                    SettingsCheckRow(title: tr("Language"), detail: tr("Interface language")) {
                        SegmentedPills(selection: $appState.language, options: AppLanguage.allCases, label: \.displayName)
                    }
                    Divider().padding(.leading, 18)
                    SettingsCheckRow(title: tr("Launch at Login"), detail: tr("Open Laradeck when you log in")) {
                        Toggle("", isOn: $appState.launchAtLogin).toggleStyle(.switch).labelsHidden()
                    }
                    Divider().padding(.leading, 18)
                    SettingsCheckRow(
                        title: tr("Confirm Before Stop All"),
                        detail: tr("Ask before stopping every process in a project")
                    ) {
                        Toggle("", isOn: $appState.confirmBeforeStopAll).toggleStyle(.switch).labelsHidden()
                    }
                    Divider().padding(.leading, 18)
                    SettingsCheckRow(title: tr("Terminal"), detail: tr("App used to open a shell in the project folder")) {
                        Picker("", selection: $appState.preferredTerminal) {
                            ForEach(TerminalLauncher.installedTerminals(), id: \.self) { terminal in
                                Text(terminal.displayName).tag(terminal)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Divider().padding(.leading, 18)
                    SettingsCheckRow(
                        title: tr("Start Databases When Laradeck Opens"),
                        detail: tr("Databases marked “Start When Laradeck Opens”; they keep running after you quit Laradeck")
                    ) {
                        Toggle("", isOn: $databaseManager.startOnLaunch).toggleStyle(.switch).labelsHidden()
                    }
                }

                SectionCard(tr("Updates")) {
                    updatesSection(appState: appState)
                }

                SectionCard(tr("Notifications")) {
                    notificationsSection(notificationManager: notificationManager)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DeckStyle.current.glass ? Color.clear : DeckStyle.current.header.opacity(0.35))
        .task {
            await notificationManager.refreshAuthorizationStatus()
        }
    }

    @ViewBuilder
    private func updatesSection(appState: AppState) -> some View {
        let versionCheck = appState.versionCheck
        SettingsCheckRow(title: tr("Current version"), detail: LocalAppVersion.current.marketing) {
            Button {
                Task { await versionCheck.checkForUpdates(userInitiated: true) }
            } label: {
                Label(tr("Check for Updates…"), systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.deckOutline)
            .disabled({
                if case .checking = versionCheck.status { return true }
                return false
            }())
        }

        #if SPARKLE
        Divider().padding(.leading, 18)
        SettingsCheckRow(title: tr("Automatically check for updates"), detail: updatesFooter) {
            Toggle(
                "",
                isOn: Binding(
                    get: { SparkleUpdaterController.shared.automaticallyChecksForUpdates },
                    set: { SparkleUpdaterController.shared.automaticallyChecksForUpdates = $0 }
                )
            )
            .toggleStyle(.switch)
            .labelsHidden()
        }
        #else
        Text(updatesFooter)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        #endif

        switch versionCheck.status {
        case .idle:
            EmptyView()
        case .checking:
            Label(tr("Checking…"), systemImage: "arrow.triangle.2.circlepath")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
        case .upToDate:
            Label(tr("You're up to date"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
        case .updateAvailable(let info):
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("Version {1} is available", info.latest), systemImage: "arrow.down.app.fill")
                    .font(.caption)
                HStack {
                    Button {
                        versionCheck.openUpdate()
                    } label: {
                        Label(
                            AppDistributionChannel.current == .appStore ? tr("Open App Store") : tr("Update"),
                            systemImage: "arrow.down.app.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button {
                        versionCheck.skipThisVersion()
                    } label: {
                        Label(tr("Skip This Version"), systemImage: "forward")
                    }
                    .buttonStyle(.deckOutline)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        case .failed(let message):
            NoticeBanner(tone: .warning, message: message)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func notificationsSection(notificationManager: NotificationManager) -> some View {
        @Bindable var notificationManager = notificationManager
        SettingsCheckRow(title: tr("Enable Notifications"), detail: notificationsDetail(notificationManager)) {
            Toggle("", isOn: $notificationManager.notificationsEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .onChange(of: notificationManager.notificationsEnabled) { _, enabled in
                    if enabled {
                        Task { await notificationManager.requestAuthorization() }
                    }
                }
        }

        if notificationManager.notificationsEnabled {
            Divider().padding(.leading, 18)
            SettingsCheckRow(title: tr("Process start & stop"), detail: tr("When a single process starts or stops")) {
                Toggle("", isOn: $notificationManager.notifyProcessActivity).toggleStyle(.switch).labelsHidden()
            }
            Divider().padding(.leading, 18)
            SettingsCheckRow(title: tr("Process failures"), detail: tr("When a process exits with an error")) {
                Toggle("", isOn: $notificationManager.notifyProcessFailures).toggleStyle(.switch).labelsHidden()
            }
            Divider().padding(.leading, 18)
            SettingsCheckRow(title: tr("Docker / Sail errors"), detail: tr("When Docker or Sail reports a problem")) {
                Toggle("", isOn: $notificationManager.notifyDockerFailures).toggleStyle(.switch).labelsHidden()
            }
        }

        if notificationManager.authorizationStatus == .denied {
            Divider().padding(.leading, 18)
            Button {
                openNotificationSettings()
            } label: {
                Label(tr("Open Notification Settings"), systemImage: "bell.badge")
            }
            .buttonStyle(.deckOutline)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
    }

    private var updatesFooter: String {
        switch AppDistributionChannel.current {
        case .appStore:
            return tr("Laradeck checks a version feed on launch. Install updates from the Mac App Store.")
        case .direct:
            #if SPARKLE
            return tr("Laradeck checks for updates in the background. Sparkle installs direct (Developer ID) builds.")
            #else
            return tr("Laradeck checks a version feed on launch and can open the download page when an update is available.")
            #endif
        }
    }

    private func notificationsDetail(_ notificationManager: NotificationManager) -> String {
        switch notificationManager.authorizationStatus {
        case .authorized:
            tr("Single play/stop shows the process name; Start All / Stop All shows the project name.")
        case .denied:
            tr("Notifications are blocked in System Settings.")
        case .notDetermined:
            tr("Laradeck will ask for permission the first time notifications are enabled.")
        default:
            ""
        }
    }

    private func openNotificationSettings() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let urlString = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}