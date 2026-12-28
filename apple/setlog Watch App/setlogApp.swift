//
//  setlogApp.swift
//  setlog Watch App
//
//  Created by Dmitrii Kurunov on 08.09.2026.
//

import SwiftUI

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

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            if model.current == nil {
                StartView()
            } else {
                WorkoutView()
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
