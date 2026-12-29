import SwiftUI
import WTCore

struct StartView: View {
    private struct Choice {
        let template: Template?
    }

    @Binding var path: [LiveRoute]
    @Environment(WorkoutModel.self) private var model
    @State private var second: Choice?

    var body: some View {
        List {
            if model.live != nil {
                Button("Идет на iPhone") {
                    path = LiveRoute.path(to: model.live)
                }
                .foregroundStyle(.green)
            }
            Button("Пустая тренировка") {
                start(nil)
            }
            Section("Шаблоны") {
                if model.templates.isEmpty {
                    Text("Шаблонов нет")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.templates, id: \.id) { template in
                    Button {
                        start(template)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(template.name)
                            Text(exerciseNames(template))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .navigationTitle("setlog")
        .confirmationDialog(
            "На iPhone уже идет тренировка. Начать вторую?",
            isPresented: Binding(get: { second != nil }, set: {
                if !$0 {
                    second = nil
                }
            }),
            titleVisibility: .visible,
            presenting: second
        ) { choice in
            Button("Начать") { model.start(template: choice.template) }
            Button("Назад", role: .cancel) {}
        }
    }

    private func start(_ template: Template?) {
        if model.live == nil {
            model.start(template: template)
        } else {
            second = Choice(template: template)
        }
    }

    private func exerciseNames(_ template: Template) -> String {
        template.items.compactMap { model.exercise(id: $0.exerciseID)?.name }.joined(separator: ", ")
    }
}
