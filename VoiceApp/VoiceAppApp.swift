//
//  VoiceAppApp.swift
//  VoiceApp
//
//  Created by SenthilKumar on 14/09/25.
//

import SwiftUI

@main
struct VoiceAppApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
