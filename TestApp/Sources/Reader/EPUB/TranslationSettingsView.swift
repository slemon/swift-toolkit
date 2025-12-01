//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

import ReadiumNavigator
import SwiftUI

struct TranslationSettingsView: View {
    @State private var settings: TranslationSettings
    let onSettingsChanged: (TranslationSettings) -> Void
    let onClearCache: () -> Void
    let onDismiss: () -> Void

    init(
        settings: TranslationSettings,
        onSettingsChanged: @escaping (TranslationSettings) -> Void,
        onClearCache: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self._settings = State(initialValue: settings)
        self.onSettingsChanged = onSettingsChanged
        self.onClearCache = onClearCache
        self.onDismiss = onDismiss
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Toggle("Enable Translation", isOn: $settings.isEnabled)
                        .onChange(of: settings.isEnabled) { _ in
                            onSettingsChanged(settings)
                        }

                    Toggle("Show Translations", isOn: $settings.showTranslations)
                        .onChange(of: settings.showTranslations) { _ in
                            onSettingsChanged(settings)
                        }
                        .disabled(!settings.isEnabled)
                } header: {
                    Text("Translation")
                }

                Section {
                    Picker("Target Language", selection: $settings.targetLanguage) {
                        ForEach(TranslationLanguage.allCases, id: \.self) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                    .onChange(of: settings.targetLanguage) { _ in
                        onSettingsChanged(settings)
                    }
                    .disabled(!settings.isEnabled)
                } header: {
                    Text("Language")
                }

                Section {
                    Stepper("Preload \(settings.preloadPageCount) pages", value: $settings.preloadPageCount, in: 1 ... 10)
                        .onChange(of: settings.preloadPageCount) { _ in
                            onSettingsChanged(settings)
                        }
                        .disabled(!settings.isEnabled)
                } header: {
                    Text("Performance")
                } footer: {
                    Text("Number of pages to pre-translate ahead of current position.")
                }

                Section {
                    Button(role: .destructive) {
                        onClearCache()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Clear Translations")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Translation Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        onDismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    TranslationSettingsView(
        settings: TranslationSettings(),
        onSettingsChanged: { _ in },
        onClearCache: {},
        onDismiss: {}
    )
}
