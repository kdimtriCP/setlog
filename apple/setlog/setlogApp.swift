//
//  setlogApp.swift
//  setlog
//
//  Created by Dmitrii Kurunov on 08.09.2026.
//

import SwiftUI

@main
struct setlogApp: App {
    @State private var opened = Result { try SyncModel.open() }

    var body: some Scene {
        WindowGroup {
            switch opened {
            case let .success(model):
                NavigationStack {
                    SettingsView()
                }
                .environment(model)
                .task { await model.sync() }
            case let .failure(error):
                ScrollView {
                    Text("База не открылась: \(String(describing: error))")
                }
            }
        }
    }
}
