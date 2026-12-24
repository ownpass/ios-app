import SwiftUI

/// The OwnPass mark in white on a green tile.
struct MarkTile: View {
    let size: CGFloat

    var body: some View {
        Image("Mark").resizable().scaledToFit().padding(size * 0.14)
            .frame(width: size, height: size)
            .background(Color.opGreen, in: RoundedRectangle(cornerRadius: size * 0.27))
            .accessibilityHidden(true)
    }
}

/// A scrolling body on the porcelain background.
struct Page<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.porcelain)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.opLine))
    }
}

struct Primary: View {
    let text: String
    var enabled = true
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if let symbol { Image(systemName: symbol) }
                Text(text).font(.medium())
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(.white)
            .background(Color.greenDark.opacity(enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 8))
        }
        .disabled(!enabled)
    }
}

struct Hint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).font(.text(14)).foregroundStyle(Color.muted)
    }
}

struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).font(.medium(14)).foregroundStyle(Color.muted).padding(.top, 8)
    }
}

struct Problem: View {
    let message: String?

    var body: some View {
        if let message {
            Text(message).font(.text()).foregroundStyle(Color.opRed)
        }
    }
}

/// An outlined text field. A secret one is hidden until asked for.
struct Input<Trailing: View>: View {
    let label: String
    @Binding var value: String
    var keyboard: UIKeyboardType = .default
    var secret = false
    var lines = 1
    var mono = false
    private let trailing: Trailing
    @State private var revealed = false

    init(
        label: String, value: Binding<String>, keyboard: UIKeyboardType = .default, secret: Bool = false,
        lines: Int = 1, mono: Bool = false, @ViewBuilder trailing: () -> Trailing
    ) {
        self.label = label
        _value = value
        self.keyboard = keyboard
        self.secret = secret
        self.lines = lines
        self.mono = mono
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.text(13)).foregroundStyle(Color.muted)
            HStack {
                Group {
                    if secret, !revealed {
                        SecureField(label, text: $value)
                    } else if lines > 1 {
                        TextField(label, text: $value, axis: .vertical).lineLimit(lines...12)
                    } else {
                        TextField(label, text: $value)
                    }
                }
                .font(secret || mono ? .mono() : .text())
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                if secret {
                    Button { revealed.toggle() } label: { Image(systemName: revealed ? "eye.slash" : "eye") }
                        .accessibilityLabel(revealed ? "Hide" : "Show")
                }
                trailing
            }
            .padding(12)
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.opLine))
        }
    }
}

extension Input where Trailing == EmptyView {
    init(
        label: String, value: Binding<String>, keyboard: UIKeyboardType = .default, secret: Bool = false,
        lines: Int = 1, mono: Bool = false
    ) {
        self.init(label: label, value: value, keyboard: keyboard, secret: secret, lines: lines, mono: mono) { EmptyView() }
    }
}
