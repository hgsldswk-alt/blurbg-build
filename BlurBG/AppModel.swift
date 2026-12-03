import CoreImage
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct Recent: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var mode: Mode
    var file: String
}

struct SavedResult: Equatable {
    var width: Int
    var height: Int
    var png: Bool
    var files = false
}

struct ExportedPhoto: FileDocument {
    static var readableContentTypes: [UTType] { [.jpeg, .png] }
    var data: Data
    var type: UTType
    var width: Int
    var height: Int
    var features: Set<Feature>
    var pro: Bool
    var mode: Mode
    var source: String

    init(data: Data, type: UTType, width: Int, height: Int, features: Set<Feature>, pro: Bool, mode: Mode, source: String) {
        self.data = data
        self.type = type
        self.width = width
        self.height = height
        self.features = features
        self.pro = pro
        self.mode = mode
        self.source = source
    }

    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: self.data)
    }
}

enum Screen: Equatable { case home, editor, done }

@MainActor
final class AppModel: ObservableObject {
    @Published var screen: Screen = .home
    @Published var look = Look()
    @Published private(set) var preview: UIImage?
    @Published private(set) var original: UIImage?
    @Published private(set) var personFound = true
    @Published private(set) var busy = false
    @Published var message: String?
    @Published var paywall = false
    @Published private(set) var saved: SavedResult?
    @Published private(set) var recents: [Recent] = []
    @Published private(set) var ledger = Ledger()
    @Published var askRating = false
    @Published var refining = false
    @Published var brushAdd = true
    @Published var brushSize: CGFloat = 0.04
    @Published private(set) var strokes: [Stroke] = []
    @Published private(set) var redoStack: [Stroke] = []
    @Published var fileOffer = false
    @Published private(set) var pendingFile: ExportedPhoto?

    private var input: PhotoInput?
    private var mask: CIImage?
    private var small: CIImage?
    private var smallMask: CIImage?
    private var renderTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        if Launch.freshInstall || Launch.seed {
            self.defaults.removeObject(forKey: "ledger")
            self.defaults.removeObject(forKey: "recents")
        }
        if let data = self.defaults.data(forKey: "ledger"), let value = try? JSONDecoder().decode(Ledger.self, from: data) {
            self.ledger = value
        }
        self.ledger.tasted.formUnion(TasteVault.read())
        if let data = self.defaults.data(forKey: "recents"), let value = try? JSONDecoder().decode([Recent].self, from: data) {
            self.recents = value.filter { FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent($0.file).path) }
        }
        if Launch.screenshots { self.seedRecents() }
    }

    static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("recents", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var copy = url
        try? copy.setResourceValues(values)
        return url
    }

    var needsOffer: Bool { !self.ledger.sawOffer }

    func dismissOffer() {
        self.ledger.sawOffer = true
        self.persist()
    }


    func open(_ data: Data) async {
        await self.open(data, seedMask: nil)
    }

    private func open(_ data: Data, seedMask: CGImage?) async {
        self.busy = true
        self.message = nil
        defer { self.busy = false }
        do {
            let input = try await Task.detached(priority: .userInitiated) { try PhotoInput(data: data) }.value
            let (mask, found, depth) = try await Task.detached(priority: .userInitiated) { () -> (CIImage, Bool, CIImage?) in
                #if DEBUG && targetEnvironment(simulator)
                if let seedMask, seedMask.width == input.width, seedMask.height == input.height {
                    let fixture = CIImage(cgImage: seedMask, options: [.colorSpace: NSNull()])
                    let coverage = Blurrer.coverage(fixture)
                    if coverage > 0.012 && coverage < 0.98 { return (fixture, true, nil) }
                }
                #endif
                let mask = try Blurrer.personMask(for: input.image)
                let found = Blurrer.coverage(mask) > 0.012
                return (mask, found, found ? nil : Blurrer.depthMask(data: data, extent: input.image.extent))
            }.value
            self.input = input
            self.personFound = found
            self.look.focus = found || depth != nil ? nil : CGPoint(x: 0.5, y: 0.5)
            self.mask = found ? mask
                : depth ?? Blurrer.focusMask(extent: input.image.extent, focus: CGPoint(x: 0.5, y: 0.5))
            self.small = Imaging.scaled(input.image, longest: Blurrer.previewLongest)
            self.smallMask = self.small.map { Blurrer.fit(self.mask!, to: $0.extent) }
            if let small = self.small { self.original = UIImage(cgImage: try Imaging.render(small)) }
            self.saved = nil
            self.strokes = []
            self.redoStack = []
            self.refining = false
            self.screen = .editor
            self.refresh()
        } catch {
            self.message = (error as? LocalizedError)?.errorDescription ?? L.t("issue.unreadable")
        }
    }

    func openSeed(pet: Bool = false) async {
        let name = pet ? "SeedPet" : "SeedPortrait"
        guard let image = UIImage(named: name), let data = image.jpegData(compressionQuality: 0.95) else { return }
        #if DEBUG && targetEnvironment(simulator)
        if Launch.seed, !Launch.args.contains("-vision-only"), let mask = UIImage(named: name + "Mask")?.cgImage {
            await self.open(data, seedMask: mask)
            return
        }
        #endif
        await self.open(data)
    }

    func setFocus(_ point: CGPoint) {
        guard let input = self.input, !self.personFound else { return }
        self.look.focus = point
        self.mask = Blurrer.focusMask(extent: input.image.extent, focus: point)
        self.smallMask = self.small.map { Blurrer.fit(self.mask!, to: $0.extent) }
        self.refresh()
    }


    func beginStroke(at point: CGPoint) {
        self.strokes.append(Stroke(points: [point], radius: self.brushSize, add: self.brushAdd))
        self.redoStack = []
        self.refresh()
    }

    func extendStroke(to point: CGPoint) {
        guard !self.strokes.isEmpty else { return self.beginStroke(at: point) }
        self.strokes[self.strokes.count - 1].points.append(point)
        self.refresh()
    }

    func undoStroke() {
        guard let last = self.strokes.popLast() else { return }
        self.redoStack.append(last)
        self.refresh()
    }

    func redoStroke() {
        guard let last = self.redoStack.popLast() else { return }
        self.strokes.append(last)
        self.refresh()
    }

    func refresh() {
        guard let small = self.small, let base = self.smallMask else { return }
        let mask = Refine.apply(mask: base, strokes: self.strokes)
        let look = self.look
        self.renderTask?.cancel()
        self.renderTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let output = try? Blurrer.apply(image: small, mask: mask, look: look),
                      let rendered = try? Imaging.render(output) else { return nil }
                return UIImage(cgImage: rendered)
            }.value
            guard !Task.isCancelled, let image, self?.look == look else { return }
            self?.preview = image
        }
    }

    func choose(_ mode: Mode) {
        self.look.mode = mode
        if mode == .silhouette, self.look.swatch == 0 { self.look.swatch = 1 }
        if mode == .bokeh, BokehShape(rawValue: self.look.swatch) == nil { self.look.swatch = 0 }
        self.refresh()
    }

    func apply(code: String) -> Bool {
        guard var look = PresetCode.parse(code) else { return false }
        look.focus = self.look.focus
        self.look = look
        self.refresh()
        return true
    }


    func estimatedSize(fullSize: Bool) -> (Int, Int)? {
        guard let input else { return nil }
        let w = CGFloat(input.width), h = CGFloat(input.height)
        let scale = fullSize ? 1 : min(1, Blurrer.freeLongest / max(w, h))
        return (Int((w * scale).rounded()), Int((h * scale).rounded()))
    }

    func save(fullSize: Bool, pro: Bool) async {
        guard let input, let base = self.mask, !self.busy else { return }
        let mask = Refine.apply(mask: base, strokes: self.strokes)
        var features = self.look.features
        if fullSize { features.insert(.fullSize) }
        if !self.strokes.isEmpty { features.insert(.refine) }
        guard self.ledger.allows(features, pro: pro) else { self.paywall = true; return }
        self.busy = true
        self.message = nil
        defer { self.busy = false }
        let look = self.look
        do {
            let (data, type, width, height) = try await Task.detached(priority: .userInitiated) {
                try Blurrer.export(image: input.image, mask: mask, look: look, fullSize: fullSize)
            }.value
            let denyTest = Launch.args.contains("-denyPhotos")
            if !Launch.seed || denyTest {
                do {
                    if denyTest { throw BlurIssue.denied }
                    try await Self.addToPhotos(data, type: type)
                } catch BlurIssue.denied {
                    self.pendingFile = ExportedPhoto(data: data, type: type, width: width, height: height,
                                                     features: features, pro: pro, mode: look.mode, source: input.key)
                    self.message = L.t("issue.denied")
                    self.fileOffer = true
                    return
                }
            }
            self.finishSave(features: features, pro: pro, mode: look.mode, source: input.key,
                            result: SavedResult(width: width, height: height, png: type == .png))
        } catch {
            self.message = (error as? LocalizedError)?.errorDescription ?? L.t("issue.save")
        }
    }

    func finishFileSave(_ result: Result<URL, Error>) {
        guard let file = self.pendingFile else { return }
        self.pendingFile = nil
        switch result {
        case .success:
            self.message = nil
            self.finishSave(features: file.features, pro: file.pro, mode: file.mode, source: file.source,
                            result: SavedResult(width: file.width, height: file.height, png: file.type == .png, files: true))
        case .failure:
            self.message = L.t("issue.denied")
        }
    }

    private func finishSave(features: Set<Feature>, pro: Bool, mode: Mode, source: String, result: SavedResult) {
        let day = Date().formatted(.iso8601.year().month().day())
        self.ledger.success(features, pro: pro, day: day, source: source.isEmpty ? nil : source)
        TasteVault.save(self.ledger.tasted)
        self.addRecent(mode: mode)
        self.persist()
        self.saved = result
        self.screen = .done
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        if !Launch.seed, self.ledger.shouldRate(version: version) {
            self.ledger.ratedVersions.insert(version)
            self.persist()
            self.askRating = true
        }
    }


    @Published private(set) var batchResults: [Bool] = []
    @Published private(set) var batchRunning = false

    func runBatch(_ items: [Data], pro: Bool) async {
        guard !items.isEmpty, !self.batchRunning else { return }
        guard self.ledger.allows([.batch], pro: pro) else { self.paywall = true; return }
        self.batchRunning = true
        self.batchResults = []
        defer { self.batchRunning = false }
        var look = Look()
        look.strength = self.look.strength
        var keys: [String] = []
        for data in items.prefix(10) {
            let ok: Bool
            do {
                let (output, type, key) = try await Task.detached(priority: .userInitiated) { () -> (Data, UTType, String) in
                    let input = try PhotoInput(data: data)
                    let mask = try Blurrer.personMask(for: input.image)
                    let usable = Blurrer.coverage(mask) > 0.012 ? mask
                        : Blurrer.depthMask(data: data, extent: input.image.extent)
                            ?? Blurrer.focusMask(extent: input.image.extent, focus: CGPoint(x: 0.5, y: 0.5))
                    let (bytes, type, _, _) = try Blurrer.export(image: input.image, mask: usable, look: look, fullSize: pro)
                    return (bytes, type, input.key)
                }.value
                if !Launch.seed { try await Self.addToPhotos(output, type: type) }
                keys.append(key)
                ok = true
            } catch { ok = false }
            self.batchResults.append(ok)
        }
        if self.batchResults.contains(true) {
            let day = Date().formatted(.iso8601.year().month().day())
            self.ledger.success([.batch], pro: pro, day: day, source: keys.first)
            for key in keys.dropFirst() { self.ledger.success([], pro: pro, day: day, source: key) }
            TasteVault.save(self.ledger.tasted)
            self.persist()
        }
    }

    private static func addToPhotos(_ data: Data, type: UTType) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw BlurIssue.denied }
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.uniformTypeIdentifier = type.identifier
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: options)
        }
    }

    func dismissMilestone() {
        self.ledger.dismissedMilestone = true
        self.persist()
    }

    func clearHistory() {
        for recent in self.recents { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(recent.file)) }
        self.recents = []
        self.ledger.saved = 0
        self.ledger.days = []
        self.ledger.sources = []
        self.persist()
    }

    func again() {
        self.input = nil
        self.mask = nil
        self.small = nil
        self.preview = nil
        self.original = nil
        self.look = Look()
        self.screen = .home
    }

    func thumbnail(_ recent: Recent) -> UIImage? {
        UIImage(contentsOfFile: Self.folder.appendingPathComponent(recent.file).path)
    }

    private func addRecent(mode: Mode) {
        guard let image = self.preview else { return }
        let size = CGSize(width: 360, height: 360 * image.size.height / max(image.size.width, 1))
        let thumb = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        let name = UUID().uuidString + ".jpg"
        guard let data = thumb.jpegData(compressionQuality: 0.8) else { return }
        try? data.write(to: Self.folder.appendingPathComponent(name))
        self.recents.insert(Recent(mode: mode, file: name), at: 0)
        while self.recents.count > 12 {
            let old = self.recents.removeLast()
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(old.file))
        }
    }

    private func seedRecents() {
        let names = ["SeedPortrait", "SeedPet"]
        self.recents = []
        for (index, name) in names.enumerated() {
            guard let image = UIImage(named: name), let data = image.jpegData(compressionQuality: 0.8) else { continue }
            let file = "seed-\(index).jpg"
            try? data.write(to: Self.folder.appendingPathComponent(file))
            self.recents.append(Recent(date: Date().addingTimeInterval(Double(-3600 * (index + 2))),
                                       mode: index == 0 ? .blur : .mono, file: file))
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(self.ledger) { self.defaults.set(data, forKey: "ledger") }
        if let data = try? JSONEncoder().encode(self.recents) { self.defaults.set(data, forKey: "recents") }
    }
}
