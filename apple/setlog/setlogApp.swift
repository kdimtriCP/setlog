//
//  setlogApp.swift
//  setlog
//
//  Created by Dmitrii Kurunov on 08.09.2026.
//

import SwiftUI
import WTCore

@main
struct setlogApp: App {
    @State private var opened = Result { try Models.open() }

    var body: some Scene {
        WindowGroup {
            switch opened {
            case let .success(models):
                TabView {
                    Tab("Упражнения", systemImage: "dumbbell") {
                        NavigationStack { ExercisesView() }
                    }
                    Tab("Шаблоны", systemImage: "list.bullet.rectangle") {
                        NavigationStack { TemplatesView() }
                    }
                    Tab("История", systemImage: "calendar") {
                        NavigationStack { HistoryView() }
                    }
                    Tab("Настройки", systemImage: "gearshape") {
                        NavigationStack { SettingsView() }
                    }
                }
                .environment(models.sync)
                .environment(models.console)
                .environment(models.watch)
                .task {
                    await models.sync.sync()
                    models.console.reload()
                }
            case let .failure(error):
                ScrollView {
                    Text("База не открылась: \(String(describing: error))")
                }
            }
        }
    }
}

@MainActor
private struct Models {
    let sync: SyncModel
    let console: ConsoleModel
    let watch: WatchModel

    static func open() throws -> Models {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let store = try PhoneStore(path: directory.appending(path: "setlog.sqlite"))
        let link = PhoneLink(store: store, directory: directory.appending(path: "snapshots"))
        let models = Models(
            sync: SyncModel(store: store, link: link),
            console: ConsoleModel(store: store, link: link),
            watch: WatchModel(link: link)
        )
        link.activate(
            onEvents: {
                models.console.reload()
                Task {
                    await models.sync.sync()
                    models.console.reload()
                }
            },
            onState: { models.watch.update($0) }
        )
        return models
    }
}
