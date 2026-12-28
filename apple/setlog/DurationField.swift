import SwiftUI

enum DurationText {
    static func format(_ seconds: Int) -> String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct DurationField: View {
    @Binding var seconds: Int
    var placeholder = 0
    @State private var picking = false

    var body: some View {
        Button {
            if seconds == 0 {
                seconds = placeholder
            }
            picking = true
        } label: {
            Text(DurationText.format(seconds > 0 ? seconds : placeholder))
                .monospacedDigit()
                .foregroundStyle(seconds > 0 ? Color.primary : Color(.placeholderText))
        }
        .buttonStyle(.borderless)
        .popover(isPresented: $picking) {
            HStack(spacing: 0) {
                wheel("мин", value: minutes, options: Array(0 ... max(300, seconds / 60)))
                wheel("с", value: rest, options: Set(stride(from: 0, to: 60, by: 5)).union([seconds % 60]).sorted())
            }
            .frame(width: 260, height: 180)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var minutes: Binding<Int> {
        Binding(get: { seconds / 60 }, set: { seconds = $0 * 60 + seconds % 60 })
    }

    private var rest: Binding<Int> {
        Binding(get: { seconds % 60 }, set: { seconds = seconds / 60 * 60 + $0 })
    }

    private func wheel(_ unit: String, value: Binding<Int>, options: [Int]) -> some View {
        Picker(unit, selection: value) {
            ForEach(options, id: \.self) { option in
                Text("\(option) \(unit)").tag(option)
            }
        }
        .pickerStyle(.wheel)
    }
}
