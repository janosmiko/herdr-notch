import SwiftUI

/// The closed bar's size, for example to match menu bar pills. The notch follows each change at once.
struct BarSettings: View {
    @AppStorage private var height: Double
    @AppStorage("barTop") private var top = 0.0
    @AppStorage("barRadius") private var radius = 10.0
    @AppStorage("hideWhenIdle") private var hideWhenIdle = false

    init(notchHeight: CGFloat) {
        _height = AppStorage(wrappedValue: Double(notchHeight), "barHeight")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Height", $height, 16...44)
            row("Top gap", $top, 0...10)
            row("Corners", $radius, 0...22)
            HStack {
                Toggle("Hide when nothing happens", isOn: $hideWhenIdle)
                Spacer()
                Button("Fill the notch") {
                    for key in ["barHeight", "barTop", "barRadius"] { UserDefaults.standard.removeObject(forKey: key) }
                }
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 64, alignment: .leading)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue)) pt").monospacedDigit().frame(width: 42, alignment: .trailing)
        }
    }
}
