import SwiftUI
import AppKit
import UserNotifications
import DeckDesign
import DeckLocalization
import DeckProcess

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label(tr("General"), systemImage: "gearshape") }

            AppearanceSettingsView()
                .tabItem { Label(tr("Appearance"), systemImage: "paintpalette") }

            DumpsSettingsView()
                .tabItem { Label(tr("Dumps"), systemImage: "ladybug") }

            MockAPISettingsView()
                .tabItem { Label(tr("Mock APIs"), systemImage: "point.3.connected.trianglepath.dotted") }

            CommandsSettingsView()
                .tabItem { Label(tr("Commands"), systemImage: "terminal") }
        }
        .frame(width: 560, height: 520)
        .id(appState.language)
    }
}

private struct CommandsSettingsView: View {
    @State private var resolvedPaths: [String: String] = [:]
    @State private var overridePaths: [String: String] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(RuntimeResolver.laradeckTools, id: \.self) { tool in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(tr("Override path"), text: Binding(
                            get: { overridePaths[tool] ?? "" },
                            set: { newValue in
                                overridePaths[tool] = newValue
                                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                                Task {
                                    await RuntimeResolver.shared.setOverride(trimmed.isEmpty ? nil : trimmed, for: tool)
                                    await refreshResolved(for: tool)
                                }
                            }
                        ), prompt: Text(tool))
                        .font(.system(.body, design: .monospaced))

                        Text(tr("Detected: {1}", resolvedPaths[tool] ?? tr("Resolving…")))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let resolved = resolvedPaths[tool],
                           resolved != tr("Resolving…"),
                           resolved != tr("Not found"),
                           FileManager.default.fileExists(atPath: resolved) {
                            PathLinkButton(path: (resolved as NSString).deletingLastPathComponent, lineLimit: 1)
                        }
                    }
                }
            } header: {
                Text(tr("Tool Paths"))
            } footer: {
                Text(tr("Leave override empty to use auto-detection: your login shell PATH first (the same tools as in Terminal), then Homebrew."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .task {
            let saved = await RuntimeResolver.shared.overrides()
            for tool in RuntimeResolver.laradeckTools {
                overridePaths[tool] = saved[tool] ?? ""
                await refreshResolved(for: tool)
            }
        }
    }

    private func refreshResolved(for tool: String) async {
        resolvedPaths[tool] = await RuntimeResolver.shared.resolve(tool) ?? tr("Not found")
    }
}