import SwiftUI

struct EditorView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Purchases
    @State private var split: CGFloat = 1
    @State private var fullSize = false
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize?
    @GestureState private var pinch: CGFloat = 1
    @State private var drawing = false

    private func normalized(_ location: CGPoint, in container: CGSize) -> CGPoint? {
        guard let size = self.model.original?.size, size.width > 0, size.height > 0 else { return nil }
        let zoom = min(4, max(1, self.zoom * self.pinch))
        let center = CGPoint(x: container.width / 2 + self.pan.width, y: container.height / 2 + self.pan.height)
        let local = CGPoint(x: (location.x - center.x) / zoom + container.width / 2,
                            y: (location.y - center.y) / zoom + container.height / 2)
        let scale = min(container.width / size.width, container.height / size.height)
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let x = (local.x - (container.width - shown.width) / 2) / shown.width
        let y = (local.y - (container.height - shown.height) / 2) / shown.height
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }

    var body: some View {
        VStack(spacing: 12) {
            TopBar(title: "editor.title", back: self.model.again)
                .padding(.horizontal, 16)
            self.canvas
                .padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !self.model.personFound {
                        Notice(text: L.t("editor.noPerson"), warning: false)
                    }
                    if let message = self.model.message { Notice(text: message) }
                    self.modes
                    self.controls
                }
                .padding(.horizontal, 16)
            }
            self.footer
        }
        .padding(.top, 8)
        .overlay { if self.model.busy { ProgressView().controlSize(.large) } }
    }

    private var canvas: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                if let preview = self.model.preview ?? self.model.original {
                    Image(uiImage: preview).resizable().scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .accessibilityIdentifier("editor.preview")
                }
                if let original = self.model.original, self.split < 1 {
                    Image(uiImage: original).resizable().scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: proxy.size.width * (1 - self.split))
                        }
                        .accessibilityHidden(true)
                    Rectangle().fill(.white).frame(width: 2, height: proxy.size.height)
                        .offset(x: proxy.size.width * (1 - self.split) - 1)
                        .shadow(radius: 2)
                }
            }
            .background(self.model.look.mode == .silhouette ? Color(white: 0.92) : Color.clear)
            .scaleEffect(min(4, max(1, self.zoom * self.pinch)))
            .offset(self.pan)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: self.model.refining ? 0 : 12, coordinateSpace: .named("canvas"))
                .onChanged { value in
                    if self.model.refining {
                        guard let point = self.normalized(value.location, in: proxy.size) else { return }
                        if self.drawing { self.model.extendStroke(to: point) }
                        else { self.drawing = true; self.model.beginStroke(at: point) }
                    } else if self.zoom > 1.05 {
                        let start = self.panStart ?? self.pan
                        self.panStart = start
                        self.pan = CGSize(width: start.width + value.translation.width,
                                          height: start.height + value.translation.height)
                    } else {
                        self.split = 1 - min(1, max(0, value.location.x / max(proxy.size.width, 1)))
                    }
                }
                .onEnded { _ in
                    self.drawing = false
                    self.panStart = nil
                    withAnimation(.easeOut(duration: 0.25)) { self.split = 1 }
                })
            .simultaneousGesture(MagnificationGesture()
                .updating(self.$pinch) { value, state, _ in state = value }
                .onEnded { value in
                    self.zoom = min(4, max(1, self.zoom * value))
                    if self.zoom <= 1.05 { self.zoom = 1; self.pan = .zero }
                })
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                withAnimation(.easeOut(duration: 0.2)) { self.zoom = 1; self.pan = .zero }
            })
            .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named("canvas")).onEnded { value in
                guard self.zoom <= 1.05, !self.model.refining,
                      let point = self.normalized(value.location, in: proxy.size) else { return }
                self.model.setFocus(point)
            })
        }
        .coordinateSpace(name: "canvas")
        .frame(maxHeight: 380)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .bottomLeading) {
            Label(L.t(self.model.refining ? "editor.brushHint" : (self.zoom > 1.05 ? "editor.zoomHint" : "editor.compareHint")),
                  systemImage: self.zoom > 1.05 ? "arrow.up.left.and.down.right.magnifyingglass" : "arrow.left.and.right")
                .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(10)
        }
    }

    private var modes: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Mode.allCases) { mode in
                    self.modeChip(mode)
                }
            }
        }
    }

    private func modeChip(_ mode: Mode) -> some View {
        let selected = self.model.look.mode == mode
        let feature = Look(mode: mode).features
        let tasted = !self.model.ledger.allows(feature, pro: self.store.hasPro)
        return Button { self.model.choose(mode) } label: {
            VStack(spacing: 4) {
                Image(systemName: mode.icon).font(.title3)
                Text(mode.title).font(.caption.weight(.semibold)).lineLimit(1)
                if mode.premium, !self.store.hasPro {
                    Badge(text: L.t(tasted ? "badge.pro" : "badge.once"), tint: tasted ? Theme.muted : Theme.teal)
                }
            }
            .foregroundStyle(selected ? Theme.ink : Theme.teal)
            .frame(minWidth: 72, minHeight: 72)
            .padding(.horizontal, 4)
            .background(selected ? Theme.amber : .white, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: Theme.ink.opacity(0.06), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mode." + mode.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var controls: some View {
        let mode = self.model.look.mode
        VStack(alignment: .leading, spacing: 10) {
            if mode == .blur || mode == .bokeh || mode == .mono {
                HStack {
                    Text(L.t("editor.strength")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(self.model.look.strength.formatted(.percent.precision(.fractionLength(0))))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted)
                }
                Slider(value: self.$model.look.strength, in: 0...1)
                    .onChange(of: self.model.look.strength) { _, _ in self.model.refresh() }
                    .accessibilityIdentifier("editor.strength")
            }
            if mode == .bokeh {
                Text(L.t("editor.shape")).font(.subheadline.weight(.semibold))
                HStack(spacing: 10) {
                    ForEach(BokehShape.allCases) { shape in self.shapeChip(shape) }
                }
            }
            if mode == .color || mode == .silhouette {
                Text(L.t("editor.color")).font(.subheadline.weight(.semibold))
                HStack(spacing: 10) {
                    ForEach(Swatch.palette.indices, id: \.self) { index in
                        self.swatch(index)
                    }
                }
            }
            if mode == .silhouette {
                Text(L.t("editor.silhouetteNote")).font(.caption).foregroundStyle(Theme.muted)
            }
            Divider()
            self.refine
        }
        .card()
    }

    @ViewBuilder private var refine: some View {
        let tasted = !self.model.ledger.allows([.refine], pro: self.store.hasPro)
        Toggle(isOn: self.$model.refining) {
            HStack(spacing: 6) {
                Label(L.t("editor.refine"), systemImage: "paintbrush.pointed").font(.subheadline.weight(.semibold))
                if !self.store.hasPro {
                    Badge(text: L.t(tasted ? "badge.pro" : "badge.once"), tint: tasted ? Theme.muted : Theme.teal)
                }
            }
        }
        .accessibilityIdentifier("editor.refine")
        if self.model.refining {
            Picker("", selection: self.$model.brushAdd) {
                Text(L.t("editor.brushAdd")).tag(true)
                Text(L.t("editor.brushRemove")).tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editor.brushMode")
            HStack(spacing: 10) {
                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(Theme.muted)
                Slider(value: self.$model.brushSize, in: 0.01...0.12)
                    .accessibilityLabel(L.t("editor.brushSize"))
                    .accessibilityIdentifier("editor.brushSize")
                Image(systemName: "circle.fill").font(.system(size: 18)).foregroundStyle(Theme.muted)
                IconButton(icon: "arrow.uturn.backward", key: "editor.undo", id: "editor.undo", action: self.model.undoStroke)
                    .disabled(self.model.strokes.isEmpty)
                IconButton(icon: "arrow.uturn.forward", key: "editor.redo", id: "editor.redo", action: self.model.redoStroke)
                    .disabled(self.model.redoStack.isEmpty)
            }
        }
    }

    private func shapeChip(_ shape: BokehShape) -> some View {
        let selected = (BokehShape(rawValue: self.model.look.swatch) ?? .circle) == shape
        return Button {
            self.model.look.swatch = shape.rawValue
            self.model.refresh()
        } label: {
            Image(systemName: shape.icon).font(.title3)
                .foregroundStyle(selected ? Theme.ink : Theme.teal)
                .frame(width: 52, height: 44)
                .background(selected ? Theme.amber : .white, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: Theme.ink.opacity(0.06), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shape.title)
        .accessibilityIdentifier("shape.\(shape.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ index: Int) -> some View {
        let color = Swatch.palette[index]
        let selected = self.model.look.swatch == index
        return Button {
            self.model.look.swatch = index
            self.model.refresh()
        } label: {
            Circle().fill(Color(red: color.r, green: color.g, blue: color.b))
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(selected ? Theme.amber : Theme.ink.opacity(0.15), lineWidth: selected ? 3 : 1))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.f("editor.swatch", index + 1))
        .accessibilityIdentifier("swatch.\(index)")
    }

    private var sizeText: String {
        guard let size = self.model.estimatedSize(fullSize: self.fullSize) else { return "" }
        return L.f("editor.size", size.0, size.1)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack {
                Toggle(isOn: self.$fullSize) {
                    HStack(spacing: 6) {
                        Text(L.t("editor.fullSize")).font(.subheadline.weight(.semibold))
                        if !self.store.hasPro {
                            let tasted = !self.model.ledger.allows([.fullSize], pro: false)
                            Badge(text: L.t(tasted ? "badge.pro" : "badge.once"), tint: tasted ? Theme.muted : Theme.teal)
                        }
                    }
                }
                .accessibilityIdentifier("editor.fullSize")
            }
            Text(self.sizeText).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("editor.sizeText")
            PrimaryButton(key: "editor.save", icon: "square.and.arrow.down", id: "editor.save") {
                Task { await self.model.save(fullSize: self.fullSize, pro: self.store.hasPro) }
            }
            .disabled(self.model.busy || self.model.preview == nil)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
        .background(.white.opacity(0.92))
    }
}
