import PhotosUI
import StoreKit
import SwiftUI

@main
struct BlurBGApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var store = Purchases()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(self.model)
                .environmentObject(self.store)
                .task { await self.store.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Purchases
    @Environment(\.requestReview) private var requestReview
    @State private var offer = false

    var body: some View {
        ZStack {
            Theme.paper.ignoresSafeArea()
            switch self.model.screen {
            case .home: HomeView()
            case .editor: EditorView()
            case .done: DoneView()
            }
        }
        .tint(Theme.teal)
        .sheet(isPresented: self.$model.paywall) { PaywallView(first: false) }
        .sheet(isPresented: self.$offer, onDismiss: self.model.dismissOffer) { PaywallView(first: true) }
        .fileExporter(isPresented: self.$model.fileOffer, document: self.model.pendingFile,
                      contentType: self.model.pendingFile?.type ?? .jpeg, defaultFilename: "Blur Background") { result in
            self.model.finishFileSave(result)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(450))
            let wantOffer = Launch.args.contains("-offer") || (!Launch.seed && self.model.needsOffer)
            if wantOffer, !self.store.hasPro { self.offer = true }
        }
        .onChange(of: self.model.askRating) { _, ask in
            if ask { self.requestReview(); self.model.askRating = false }
        }
    }
}


struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Purchases
    @State private var item: PhotosPickerItem?
    @State private var batchItems: [PhotosPickerItem] = []
    @State private var batchSheet = false
    @State private var settings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TopBar(title: "app.title", trailing: AnyView(
                    IconButton(icon: "gearshape", key: "settings.title", id: "settings.open") { self.settings = true }))
                self.hero
                PhotosPicker(selection: self.$item, matching: .images, photoLibrary: .shared()) {
                    Label(L.t("home.pick"), systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 15))
                }
                .accessibilityIdentifier("home.pick")
                if let message = self.model.message { Notice(text: message) }
                self.tiles
                self.batch
                Text(L.t("home.recent")).font(.headline).foregroundStyle(Theme.ink)
                self.recents
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .overlay { if self.model.busy { ProgressView().controlSize(.large).accessibilityIdentifier("busy") } }
        .onChange(of: self.item) { _, value in
            guard let value else { return }
            Task {
                if let data = try? await value.loadTransferable(type: Data.self) { await self.model.open(data) }
                self.item = nil
            }
        }
        .sheet(isPresented: self.$settings) { SettingsView() }
        .sheet(isPresented: self.$batchSheet) { BatchView() }
        .onChange(of: self.batchItems) { _, value in
            guard !value.isEmpty else { return }
            let pro = self.store.hasPro
            guard self.model.ledger.allows([.batch], pro: pro) else {
                self.batchItems = []
                self.model.paywall = true
                return
            }
            self.batchSheet = true
            Task {
                var data: [Data] = []
                for item in value { if let bytes = try? await item.loadTransferable(type: Data.self) { data.append(bytes) } }
                self.batchItems = []
                await self.model.runBatch(data, pro: pro)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            let latest = self.model.recents.prefix(3).compactMap { self.model.thumbnail($0) }
            if latest.isEmpty {
                Image("Hero").resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 150)
                    .accessibilityHidden(true)
            } else {
                HStack(spacing: 8) {
                    Image(uiImage: latest[0]).resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 150).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    if latest.count > 1 {
                        VStack(spacing: 8) {
                            ForEach(1..<latest.count, id: \.self) { index in
                                Image(uiImage: latest[index]).resizable().scaledToFill()
                                    .frame(width: 92).frame(maxHeight: .infinity).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }.frame(width: 92, height: 150)
                    }
                }
                .accessibilityElement().accessibilityIdentifier("home.heroRecents")
                .accessibilityHidden(true)
            }
            Text(L.t("home.heroTitle")).font(.title3.bold()).foregroundStyle(Theme.ink)
            Text(L.t("home.heroBody")).font(.subheadline).foregroundStyle(Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.cream, Color.white], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: Theme.ink.opacity(0.07), radius: 10, y: 4)
    }

    private var tiles: some View {
        HStack(spacing: 12) {
            self.tile(icon: "person.crop.rectangle", tint: Theme.amber, key: "home.samplePortrait", id: "home.sample") {
                Task { await self.model.openSeed() }
            }
            self.tile(icon: "pawprint", tint: Theme.sage, key: "home.samplePet", id: "home.samplePet") {
                Task { await self.model.openSeed(pet: true) }
            }
        }
    }

    private func tile(icon: String, tint: Color, key: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.headline).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(tint, in: RoundedRectangle(cornerRadius: 10))
                Text(L.t(key)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .card(padding: 12)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var recents: some View {
        if self.model.recents.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack").font(.largeTitle).foregroundStyle(Theme.amber)
                Text(L.t("home.empty")).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).card(padding: 22)
            .accessibilityIdentifier("home.empty")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(self.model.recents) { recent in
                    VStack(alignment: .leading, spacing: 6) {
                        Group {
                            if let image = self.model.thumbnail(recent) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else { Theme.cream }
                        }
                        .frame(height: 120).frame(maxWidth: .infinity).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        Label(recent.mode.title, systemImage: recent.mode.icon).font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(recent.date.formatted(.relative(presentation: .named))).font(.caption2)
                            .foregroundStyle(Theme.muted)
                    }
                    .card(padding: 8)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("home.recent")
                }
            }
        }
    }

    private var batch: some View {
        let tasted = !self.model.ledger.allows([.batch], pro: self.store.hasPro)
        return PhotosPicker(selection: self.$batchItems, maxSelectionCount: 10, matching: .images, photoLibrary: .shared()) {
            HStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up").font(.headline).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Theme.teal, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("home.batch")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(L.t("home.batchDetail")).font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                if !self.store.hasPro {
                    Badge(text: L.t(tasted ? "badge.pro" : "badge.once"), tint: tasted ? Theme.muted : Theme.teal)
                }
            }
            .frame(minHeight: 44)
            .card(padding: 12)
        }
        .accessibilityIdentifier("home.batch")
    }
}

struct BatchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TopBar(title: "batch.title", trailing: AnyView(
                IconButton(icon: "xmark", key: "common.close", id: "batch.close") { self.dismiss() }))
            if self.model.batchRunning { ProgressView().frame(maxWidth: .infinity) }
            ForEach(Array(self.model.batchResults.enumerated()), id: \.offset) { index, ok in
                Label(L.f(ok ? "batch.ok" : "batch.fail", index + 1),
                      systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(ok ? Theme.teal : Theme.rose)
                    .font(.subheadline)
            }
            if !self.model.batchRunning, !self.model.batchResults.isEmpty {
                Text(L.f("batch.summary", self.model.batchResults.filter { $0 }.count, self.model.batchResults.count))
                    .font(.headline).accessibilityIdentifier("batch.summary")
            }
            Spacer()
        }
        .padding(16)
        .background(Theme.paper)
    }
}
