//
//  MyFotoCatalogApp.swift
//  MyFotoCatalog
//
//  Created by Giuseppe Frattura on 22/06/2026.
//

import SwiftUI

extension Notification.Name {
    static let openCatalogCommand = Notification.Name("MyFotoCatalog.openCatalogCommand")
    static let closeCatalogCommand = Notification.Name("MyFotoCatalog.closeCatalogCommand")
}

@main
struct MyFotoCatalogApp: App {
    @StateObject private var photoManager = PhotoManager()

    var body: some Scene {
        WindowGroup {
            ContentView(photoManager: photoManager)
                .onAppear {
                    MCPServerManager.shared.attach(photoManager: photoManager)
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Apri / Cambia Catalogo…") {
                    NotificationCenter.default.post(name: .openCatalogCommand, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)

                Menu("Cataloghi Recenti") {
                    let recents = CatalogRegistry.shared.recentCatalogs()
                    if recents.isEmpty {
                        Text("Nessun catalogo recente")
                    } else {
                        ForEach(recents) { entry in
                            Button(entry.name) {
                                UserDefaults.standard.set(entry.bookmarkData, forKey: "SelectedCatalogBookmarkData")
                                NotificationCenter.default.post(name: .openCatalogCommand, object: entry.bookmarkData)
                            }
                        }
                    }
                }

                Divider()

                Button("Chiudi Catalogo") {
                    NotificationCenter.default.post(name: .closeCatalogCommand, object: nil)
                }
                .keyboardShortcut("w", modifiers: [.command, .shift, .option])
            }
        }
        Settings {
            SettingsView(store: AISettingsStore.shared, mcpManager: MCPServerManager.shared)
        }
    }
}
