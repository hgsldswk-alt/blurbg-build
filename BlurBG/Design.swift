import SwiftUI

enum Theme {
    static let amber = Color(red: 224 / 255, green: 159 / 255, blue: 62 / 255)
    static let teal = Color(red: 51 / 255, green: 92 / 255, blue: 103 / 255)
    static let cream = Color(red: 1, green: 243 / 255, blue: 176 / 255)
    static let ink = Color(red: 0.13, green: 0.15, blue: 0.17)
    static let paper = Color(red: 0.99, green: 0.97, blue: 0.93)
    static let muted = Color(red: 0.42, green: 0.42, blue: 0.40)
    static let rose = Color(red: 0.84, green: 0.45, blue: 0.40)
    static let sage = Color(red: 0.55, green: 0.66, blue: 0.52)
}

extension View {
    func card(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: Theme.ink.opacity(0.07), radius: 10, x: 0, y: 4)
    }
}

struct PrimaryButton: View {
    let key: String
    let icon: String
    let id: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Label(L.t(self.key), systemImage: self.icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(self.filled ? Theme.ink : Theme.teal)
                .background(self.filled ? Theme.amber : Theme.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                .contentShape(RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(self.id)
    }
}

struct IconButton: View {
    let icon: String
    let key: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: self.icon).font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .background(.white, in: RoundedRectangle(cornerRadius: 13))
                .shadow(color: Theme.ink.opacity(0.06), radius: 6, y: 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t(self.key))
        .accessibilityIdentifier(self.id)
    }
}

struct TopBar: View {
    let title: String
    var back: (() -> Void)? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let back { IconButton(icon: "chevron.left", key: "nav.back", id: "nav.back", action: back) }
            Text(L.t(self.title)).font(.title2.bold()).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
        .frame(minHeight: 44)
    }
}

struct Badge: View {
    let text: String
    var tint: Color = Theme.teal
    var body: some View {
        Text(self.text).font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(self.tint, in: Capsule())
    }
}

struct Notice: View {
    let text: String
    var warning = true
    var body: some View {
        Label(self.text, systemImage: self.warning ? "exclamationmark.circle" : "checkmark.circle")
            .font(.footnote)
            .foregroundStyle(self.warning ? Theme.rose : Theme.teal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background((self.warning ? Theme.rose : Theme.teal).opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
            .accessibilityIdentifier("status.message")
    }
}
