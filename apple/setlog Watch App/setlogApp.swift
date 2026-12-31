//
//  setlogApp.swift
//  setlog Watch App
//
//  Created by Dmitrii Kurunov on 08.09.2026.
//

import SwiftUI
import WTCore

@main
struct setlog_Watch_AppApp: App {
    @WKApplicationDelegateAdaptor private var sensor: HealthSensor
    private let opened = Result { try WorkoutModel.open() }

    var body: some Scene {
        WindowGroup {
            switch opened {
            case let .success(model):
                RootView()
                    .environment(model)
            case let .failure(error):
                ScrollView {
                    Text("База не открылась: \(String(describing: error))")
                }
            }
        }
        .backgroundTask(.watchConnectivity) {
            await (try? opened.get())?.receiveContent()
        }
    }
}

struct RootView: View {
    @Environment(WorkoutModel.self) private var model
    @State private var path: [LiveRoute] = []

    var body: some View {
        Group {
            if model.current == nil {
                NavigationStack(path: $path) {
                    StartView(path: $path)
                        .navigationDestination(for: LiveRoute.self) { route in
                            switch route {
                            case .workout: LiveWorkoutView()
                            case .set: LiveSetView()
                            }
                        }
                }
            } else {
                NavigationStack {
                    WorkoutView()
                }
            }
        }
        .onChange(of: model.live?.workout.id, initial: true) {
            path = model.current == nil ? LiveRoute.path(to: model.live) : []
        }
        .onChange(of: model.live?.current == nil) { _, finished in
            guard model.current == nil, model.live != nil else {
                return
            }
            if finished, path.last == .set {
                path.removeLast()
            } else if !finished, path == [.workout] {
                path.append(.set)
            }
        }
        .alert(
            "Ошибка",
            isPresented: Binding(get: { model.error != nil }, set: {
                if !$0 {
                    model.error = nil
                }
            })
        ) {
            Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }
}
