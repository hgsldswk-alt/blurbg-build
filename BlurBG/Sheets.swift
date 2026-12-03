import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum StoreLink {
    static var url: URL? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String,
              !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }), id.first != "0" else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + id)
    }

    static func qr() -> CGImage? {
        guard let url = Self.url else { return nil }
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(url.absoluteString.utf8)
        guard let image = code.outputImage else { return nil }
        return try? Imaging.render(image.transformed(by: CGAffineTransform(scaleX: 8, y: 8)))
    }

    static var shareText: String {
        [L.t("share.text"), Self.url?.absoluteString, L.t("share.tags")]
            .compactMap { $0 }.joined(separator: "\n")
    }
}

struct ShareCard: View {
    let milestone: Int?
    var body: some View {
        VStack(spacing: 14) {
            Image("Hero").resizable().scaledToFit().frame(width: 280, height: 170)
            if let milestone {
                Text("\(milestone)").font(.system(size: 64, weight: .bold, design: .rounded)).foregroundStyle(Theme.amber)
                Text(L.t("share.milestone")).font(.title3.bold())
            } else {
                Text(L.t("app.title")).font(.title2.bold())
            }
            Text(L.t("share.line")).font(.subheadline).foregroundStyle(Theme.muted)
            if let qr = StoreLink.qr() {
                Image(decorative: qr, scale: 1).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 96, height: 96).padding(6).background(.white)
            }
            Text(L.t("share.tags")).font(.caption.weight(.semibold)).foregroundStyle(Theme.teal)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Theme.ink)
        .padding(28)
        .frame(width: 360, height: 480)
        .background(.white, in: RoundedRectangle(cornerRadius: 24))
        .padding(4)
        .background(LinearGradient(colors: [Theme.amber, Theme.teal], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 28))
    }

    @MainActor static func image(milestone: Int?) -> UIImage? {
        let renderer = ImageRenderer(content: ShareCard(milestone: milestone))
        renderer.scale = 3
        return renderer.uiImage
    }
}

struct DoneView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                TopBar(title: "done.title")
                if let preview = self.model.preview {
                    Image(uiImage: preview).resizable().scaledToFit().frame(maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(L.t(self.model.saved?.files == true ? "done.savedFiles" : "done.saved"), systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Theme.teal)
                        .accessibilityIdentifier("done.saved")
                    if let saved = self.model.saved {
                        Text(L.f("done.size", saved.width, saved.height, saved.png ? "PNG" : "JPEG"))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.ink)
                            .accessibilityIdentifier("done.size")
                    }
                    Text(L.t("done.original")).font(.caption).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                if self.model.ledger.milestoneDue { self.milestone }
                PrimaryButton(key: "done.again", icon: "photo.on.rectangle", id: "done.again", action: self.model.again)
                HStack(spacing: 10) {
                    if let card = ShareCard.image(milestone: nil) {
                        ShareLink(item: Image(uiImage: card), message: Text(StoreLink.shareText),
                                  preview: SharePreview(L.t("app.title"), image: Image(uiImage: card))) {
                            self.secondary("done.shareApp", icon: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("done.shareApp")
                    }
                    ShareLink(item: PresetCode.make(self.model.look)) {
                        self.secondary("done.shareCode", icon: "text.quote")
                    }
                    .accessibilityIdentifier("done.shareCode")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    private func secondary(_ key: String, icon: String) -> some View {
        Label(L.t(key), systemImage: icon).font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Theme.teal)
            .background(Theme.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }

    private var milestone: some View {
        HStack(spacing: 12) {
            Text("10").font(.title.bold()).foregroundStyle(Theme.amber)
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("share.milestone")).font(.subheadline.weight(.semibold))
                if let card = ShareCard.image(milestone: 10) {
                    ShareLink(item: Image(uiImage: card), message: Text(StoreLink.shareText),
                              preview: SharePreview(L.t("share.milestone"), image: Image(uiImage: card))) {
                        Text(L.t("done.shareMilestone")).font(.caption.weight(.semibold))
                    }
                }
            }
            Spacer()
            Button { self.model.dismissMilestone() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel(L.t("common.close"))
        }
        .card()
        .accessibilityIdentifier("done.milestone")
    }
}

struct PaywallView: View {
    let first: Bool
    @EnvironmentObject private var store: Purchases
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Spacer()
                    Button { self.dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(L.t("common.close"))
                    .accessibilityIdentifier("paywall.close")
                }
                Image("Hero").resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 130)
                Text(L.t("paywall.title")).font(.title2.bold()).foregroundStyle(Theme.ink)
                Text(L.t("paywall.free")).font(.subheadline).foregroundStyle(Theme.muted)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(["bokeh", "mono", "color", "silhouette", "refine", "batch", "fullSize"], id: \.self) { key in
                        Label(L.t("paywall.item." + key), systemImage: "checkmark.seal.fill")
                            .font(.subheadline).foregroundStyle(Theme.ink)
                    }
                }
                .card()
                Text(L.t("paywall.once")).font(.footnote).foregroundStyle(Theme.muted)
                PrimaryButton(key: "paywall.buy", icon: "lock.open", id: "paywall.buy") {
                    Task { await self.store.buy(); if self.store.hasPro { self.dismiss() } }
                }
                Text(self.store.displayPrice.map { L.f("paywall.price", $0) } ?? L.t("paywall.priceLoading"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("paywall.price")
                Button(L.t("paywall.restore")) { Task { await self.store.restore() } }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("paywall.restore")
                if let message = self.store.message { Notice(text: message) }
            }
            .padding(20)
        }
        .background(Theme.paper)
        .accessibilityIdentifier(self.first ? "paywall.first" : "paywall")
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var note: String?
    @State private var confirmClear = false

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TopBar(title: "settings.title", trailing: AnyView(
                    IconButton(icon: "xmark", key: "common.close", id: "settings.close") { self.dismiss() }))
                self.row("doc.on.clipboard", Theme.amber, "settings.paste", id: "settings.paste") {
                    let text = UIPasteboard.general.string ?? ""
                    self.note = L.t(self.model.apply(code: text) ? "settings.pasteOK" : "issue.code")
                }
                if !self.store.hasPro {
                    self.row("lock.open", Theme.teal, "settings.unlock", id: "settings.unlock") {
                        self.dismiss()
                        self.model.paywall = true
                    }
                }
                self.row("arrow.clockwise", Theme.sage, "paywall.restore", id: "settings.restore") {
                    Task { await self.store.restore(); self.note = self.store.message }
                }
                self.row("trash", Theme.rose, "settings.clear", id: "settings.clear") { self.confirmClear = true }
                self.row("envelope", Theme.teal, "settings.feedback", id: "settings.feedback") {
                    let subject = "Blur%20Background%20\(self.version)%20Feedback"
                    if let url = URL(string: "mailto:2522855586@qq.com?subject=" + subject) { self.openURL(url) }
                }
                Text("2522855586@qq.com").font(.caption).foregroundStyle(Theme.muted).padding(.leading, 4)
                if let note { Notice(text: note, warning: false) }
                Text(L.t("settings.privacy")).font(.footnote).foregroundStyle(Theme.muted).card()
            }
            .padding(16)
        }
        .background(Theme.paper)
        .confirmationDialog(L.t("settings.clear"), isPresented: self.$confirmClear) {
            Button(L.t("settings.clearConfirm"), role: .destructive) { self.model.clearHistory() }
        }
    }

    private func row(_ icon: String, _ tint: Color, _ key: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(tint, in: RoundedRectangle(cornerRadius: 10))
                Text(L.t(key)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 44)
            .card(padding: 10)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
