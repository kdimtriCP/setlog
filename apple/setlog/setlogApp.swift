//
//  setlogApp.swift
//  setlog
//
//  Created by Dmitrii Kurunov on 08.09.2026.
//

import SwiftUI
import UserNotifications
import WTCore

@main
struct setlogApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let opened = Result { try Models.open() }

    init() {
        if let models = try? opened.get() {
            BackgroundRefresh.register(models.refresh)
        }
        UNUserNotificationCenter.current().delegate = RestNotification.presenter
    }

    var body: some Scene {
        WindowGroup {
            switch opened {
            case let .success(models):
                TabView {
                    Tab("Тренировка", systemImage: "figure.strengthtraining.traditional") {
                        NavigationStack { WorkoutTab() }
                    }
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
                .environment(models.workout)
            case let .failure(error):
                ScrollView {
                    Text("База не открылась: \(String(describing: error))")
                }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active, let models = try? opened.get() {
                BackgroundTime.run(models.refresh)
            }
        }
    }
}

@MainActor
private struct Models {
    let sync: SyncModel
    let console: ConsoleModel
    let watch: WatchModel
    let workout: WorkoutModel

    static func open() throws -> Models {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let store = try PhoneStore(path: directory.appending(path: "setlog.sqlite"))
        let link = PhoneLink(store: store, directory: directory.appending(path: "snapshots"))
        let health = HealthWorkout()
        let models = Models(
            sync: SyncModel(store: store, link: link),
            console: ConsoleModel(store: store, link: link, health: health),
            watch: WatchModel(link: link),
            workout: WorkoutModel(store: store, health: health, link: link)
        )
        models.workout.onFinished = {
            BackgroundTime.run { await models.sync.sync() }
        }
        link.activate(
            onEvents: {
                models.console.reload()
                await models.refresh()
            },
            onState: { models.watch.update($0) }
        )
        return models
    }

    func refresh() async {
        await sync.sync()
        console.reload()
        workout.reload()
    }
}
