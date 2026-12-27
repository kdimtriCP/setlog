import SwiftUI
import WTCore

struct SettingsView: View {
    @Environment(SyncModel.self) private var model
    @Environment(WatchModel.self) private var watch
    @State private var bugToken = BugReport.token
    @State private var savedBugToken = BugReport.token

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Сервер") {
                TextField("host:port", text: $model.address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Токен", text: $model.token)
                Button("Сохранить", action: model.save)
                    .disabled(!model.canSave)
            }
            Section("Синхронизация") {
                LabeledContent("Последний успех") {
                    if let lastSuccess = model.status?.lastSuccess {
                        Text(lastSuccess, format: .dateTime.day().month().hour().minute().second())
                    } else {
                        Text("не было")
                    }
                }
                LabeledContent("В очереди", value: model.status?.outboxCount ?? 0, format: .number)
                if let error = model.error {
                    Text(error)
                        .foregroundStyle(.red)
                }
                Button {
                    BackgroundTime.run { await model.sync() }
                } label: {
                    HStack {
                        Text("Синхронизировать")
                        if model.isSyncing {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(model.server == nil || model.isSyncing)
            }
            Section("Часы") {
                LabeledContent("Снапшот", value: watch.state.label)
                if case let .failed(error) = watch.state {
                    Text(error)
                        .foregroundStyle(.red)
                }
                Button("Пересобрать снапшот для часов", action: watch.rebuildSnapshot)
                    .disabled(watch.state == .unavailable)
            }
            Section("Troublemaker") {
                SecureField("Токен", text: $bugToken)
                Button("Сохранить") {
                    try? BugReport.save(bugToken)
                    savedBugToken = BugReport.token
                }
                .disabled(bugToken == savedBugToken)
            }
            Section("Устройство") {
                Text(model.deviceID)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("Настройки")
        .onAppear(perform: model.refresh)
    }
}

extension WatchState {
    var label: String {
        switch self {
        case .unavailable: "часов нет"
        case .sending: "отправляется"
        case .delivered: "доставлен"
        case .failed: "ошибка"
        }
    }
}
