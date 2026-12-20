import SwiftUI

/// A number box that updates on every keystroke. SwiftUI's own version can wait until you leave the field,
/// which loses the number if you go straight to Save.
struct NumberField: View {
    var placeholder: String
    @Binding var value: Double?
    var decimals = true
    @State private var text = ""

    init(_ placeholder: String, value: Binding<Double?>) {
        self.placeholder = placeholder
        _value = value
        _text = State(initialValue: Self.show(value.wrappedValue))
    }
    init(_ placeholder: String, value: Binding<Double>) {
        self.init(placeholder, value: Binding<Double?>(get: { value.wrappedValue }, set: { value.wrappedValue = $0 ?? 0 }))
    }
    init(_ placeholder: String, value: Binding<Int?>) {
        self.init(placeholder, value: Binding<Double?>(get: { value.wrappedValue.map(Double.init) }, set: { value.wrappedValue = $0.map(Self.int) }))
        decimals = false
    }
    init(_ placeholder: String, value: Binding<Int>) {
        self.init(placeholder, value: Binding<Double?>(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Self.int($0 ?? 0) }))
        decimals = false
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(decimals ? .decimalPad : .numberPad)
            .multilineTextAlignment(.trailing)
            .onChange(of: text) { if Self.read(text) != value { value = Self.read(text) } }
            // Follow changes made elsewhere, such as an estimate arriving, without fighting what's being typed.
            .onChange(of: value) { if (Self.read(text) ?? 0) != (value ?? 0) { text = Self.show(value) } }
    }

    private static func int(_ n: Double) -> Int { Int(min(max(n, 0), 1_000_000)) }
    private static func show(_ value: Double?) -> String {
        value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) } ?? ""
    }
    private static func read(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }
}
