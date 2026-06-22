//
//  MyFotoCatalogApp.swift
//  MyFotoCatalog
//
//  Created by Giuseppe Frattura on 22/06/2026.
//

import SwiftUI
import CoreData

@main
struct MyFotoCatalogApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
