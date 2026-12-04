import DeckDesign
import DeckLocalization
import SwiftUI

/// Settings → Appearance: DeckKit theme cards and toggles.
struct AppearanceSettingsView: View {
    var body: some View {
        Form {
            Section {
                ThemeSettingsView()
            } header: {
                Text(tr("Theme"))
            } footer: {
                Text(tr("“Sync with OS” only follows macOS light/dark for the selected theme family (e.g. Snowflake / Snowflake Light), without changing your palette."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}