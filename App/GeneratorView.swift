import OwnPassCore
import SwiftUI

private enum Mode: String, CaseIterable {
    case characters = "Characters", words = "Words", sentence = "Sentence"
}

private struct Options: Equatable {
    var mode = Mode.characters
    var length = 20
    var lower = true
    var upper = true
    var digits = true
    var symbols = true
    var words = 5
    var separator = "-"
    var capitals = true
    var number = true
    var sentences = 2

    func generate() -> Generated {
        switch mode {
        case .characters:
            randomPassword(length: length, lower: lower, upper: upper, digits: digits, symbols: symbols)
        case .words:
            wordPassphrase(count: words, separator: separator, capitalize: capitals, number: number)
        case .sentence:
            sentencePassphrase(sentences: sentences)
        }
    }
}

/// `onUse` is set when the generator was opened to fill a field.
struct GeneratorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    private let onUse: ((String) -> Void)?
    @State private var settings = Options()
    @State private var made = Generated(text: "", bits: 0)

    init(onUse: ((String) -> Void)? = nil) {
        self.onUse = onUse
    }

    var body: some View {
        Page {
            Picker("Mode", selection: $settings.mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text(highlighted(made.text.isEmpty ? "Choose at least one kind of character." : made.text))
                        .font(.mono(20))
                    if !made.text.isEmpty { Hint("\(rate(made.bits).rawValue) · about \(Int(made.bits.rounded())) bits") }
                }
                .padding(16)
            }
            Card {
                VStack(spacing: 12) {
                    switch settings.mode {
                    case .characters:
                        count("Length", $settings.length, 8...64)
                        Toggle("Lowercase", isOn: $settings.lower)
                        Toggle("Uppercase", isOn: $settings.upper)
                        Toggle("Digits", isOn: $settings.digits)
                        Toggle("Symbols", isOn: $settings.symbols)
                    case .words:
                        count("Number of words", $settings.words, 3...10)
                        HStack {
                            Text("Separator")
                            Spacer()
                            Picker("Separator", selection: $settings.separator) {
                                Text("Hyphen -").tag("-")
                                Text("Space").tag(" ")
                                Text("Dot .").tag(".")
                                Text("Underscore _").tag("_")
                            }
                        }
                        Toggle("Capital letters", isOn: $settings.capitals)
                        Toggle("Include a number", isOn: $settings.number)
                    case .sentence:
                        count("Number of sentences", $settings.sentences, 1...4)
                    }
                }
                .font(.text())
                .padding(16)
            }
            if let onUse {
                Primary(text: "Use this password", enabled: !made.text.isEmpty) { onUse(made.text) }
            }
            Primary(text: "Copy", enabled: !made.text.isEmpty, symbol: "doc.on.doc") {
                app.copy("Password", made.text, secret: true)
            }
        }
        .navigationTitle("Generator")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onUse != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button { made = settings.generate() } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Generate again")
            }
        }
        .onAppear { if made.text.isEmpty { made = settings.generate() } }
        .onChange(of: settings) { made = settings.generate() }
    }

    private func count(_ label: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        VStack {
            HStack {
                Text(label)
                Spacer()
                Text("\(value.wrappedValue)").font(.bold())
            }
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound), step: 1
            )
            .accessibilityLabel(label)
        }
    }
}
