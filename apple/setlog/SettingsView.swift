import SwiftUI
import WTCore

struct SettingsView: View {
    @Environment(SyncModel.self) private var model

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
                    Task { await model.sync() }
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
