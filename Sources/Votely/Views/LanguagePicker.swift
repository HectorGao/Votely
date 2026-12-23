import SwiftUI

struct LanguagePicker: View {
    let workspace: Workspace

    var body: some View {
        let language = AppLanguage.shared
        HStack(spacing: 5) {
            Image(systemName: "globe").foregroundStyle(Ink.muted).accessibilityHidden(true)
            Picker(L("语言"), selection: Binding(get: { language.choice }, set: workspace.setLanguage)) {
                ForEach(LanguageChoice.allCases, id: \.self) { choice in
                    Text(verbatim: choice.title).tag(choice)
                }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }
        .hoverHelp(L("切换界面语言，不改变口述语言"))
        .disabled(workspace.voice.phase != .ready)
    }
}
