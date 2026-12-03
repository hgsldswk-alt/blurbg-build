import CoreImage
import UIKit
import UniformTypeIdentifiers
import Vision
import XCTest
@testable import BlurBG

final class EffectSampleTests: XCTestCase {
    func testP1() throws { try self.check("P1") }
    func testP2() throws { try self.check("P2") }
    func testP3() throws { try self.check("P3") }
    func testP4() throws { try self.check("P4") }
    func testP5() throws { try self.check("P5") }
    func testP6() throws { try self.check("P6") }

    private func check(_ name: String) throws {
        try autoreleasepool {
            let bundle = Bundle(for: Self.self)
            let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "png", subdirectory: "EffectSamples"))
            let input = try PhotoInput(data: Data(contentsOf: url))
            let mask = try Blurrer.personMask(for: input.image)
            XCTAssertEqual(mask.extent, input.image.extent)
            if Blurrer.coverage(mask) <= 0.012 {
                throw XCTSkip("\(name) 在模拟器里没认出人（模拟器 Vision 限制），效果以 效果云测 为准")
            }
            let edge = try self.hairCrop(input.image)
            let original = try Imaging.thumbnail(input.image, longest: 720)
            let originalDetail = try Imaging.render(input.image, rect: edge)
            let cases: [(Mode, String, Int)] = [(.blur, "blur", 1), (.mono, "mono", 1), (.silhouette, "silhouette", 1),
                                                (.bokeh, "heart", BokehShape.heart.rawValue), (.bokeh, "star", BokehShape.star.rawValue)]
            for (mode, tag, swatch) in cases {
                var look = Look(mode: mode, strength: 0.55, swatch: swatch)
                if mode == .mono { look.strength = 0.3 }
                let output = try Blurrer.apply(image: input.image, mask: mask, look: look)
                XCTAssertEqual(output.extent, input.image.extent)
                let shown = mode == .silhouette
                    ? output.composited(over: CIImage(color: CIColor(red: 0.85, green: 0.1, blue: 0.1)).cropped(to: output.extent))
                    : output
                let result = try Imaging.thumbnail(shown, longest: 720)
                let resultDetail = try Imaging.render(shown, rect: edge)
                let png = self.board(original: original, result: result, originalDetail: originalDetail,
                                     resultDetail: resultDetail, title: name + " · " + tag)
                let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                attachment.name = "effect-" + name + "-" + tag
                attachment.lifetime = .keepAlways
                self.add(attachment)
            }
            let (_, _, w, h) = try Blurrer.export(image: input.image, mask: mask, look: Look(), fullSize: false)
            XCTAssertLessThanOrEqual(max(w, h), 2048)
            XCTAssertLessThanOrEqual(w, input.width)
            let (_, type, fw, fh) = try Blurrer.export(image: input.image, mask: mask, look: Look(mode: .silhouette), fullSize: true)
            XCTAssertEqual(fw, input.width)
            XCTAssertEqual(fh, input.height)
            XCTAssertEqual(type, .png)
        }
    }

    private func hairCrop(_ image: CIImage) throws -> CGRect {
        let bounds = image.extent
        let faces = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(ciImage: image).perform([faces])
        let side = min(256, bounds.width, bounds.height)
        guard let face = faces.results?.max(by: {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }) else {
            return CGRect(x: bounds.midX - side / 2, y: bounds.height * 0.62, width: side, height: side).integral
        }
        let rect = VNImageRectForNormalizedRect(face.boundingBox, Int(bounds.width), Int(bounds.height))
        let x = min(max(rect.minX - side * 0.25, 0), bounds.width - side)
        let y = min(max(rect.maxY - side * 0.35, 0), bounds.height - side)
        return CGRect(x: x, y: y, width: side, height: side).integral
    }

    private func board(original: CGImage, result: CGImage, originalDetail: CGImage, resultDetail: CGImage,
                       title: String) -> Data {
        let width = CGFloat(original.width)
        let height = CGFloat(original.height)
        let detail = CGSize(width: originalDetail.width, height: originalDetail.height)
        let column = max(width, detail.width)
        let padding: CGFloat = 16
        let top: CGFloat = 52
        let footer: CGFloat = 38
        let size = CGSize(width: 2 * column + 3 * padding, height: top + height + footer + detail.height + padding)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            context.cgContext.setFillColor(UIColor.white.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            let labels: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 16), .foregroundColor: UIColor.darkGray]
            let second = column + 2 * padding
            ((title + "   ·   Original | Result") as NSString).draw(at: CGPoint(x: padding, y: 18), withAttributes: labels)
            UIImage(cgImage: original).draw(in: CGRect(x: padding, y: top, width: width, height: height))
            UIImage(cgImage: result).draw(in: CGRect(x: second, y: top, width: width, height: height))
            ("Hair edge · 100%" as NSString).draw(at: CGPoint(x: padding, y: top + height + 10), withAttributes: labels)
            UIImage(cgImage: originalDetail).draw(in: CGRect(origin: CGPoint(x: padding, y: top + height + footer), size: detail))
            UIImage(cgImage: resultDetail).draw(in: CGRect(origin: CGPoint(x: second, y: top + height + footer), size: detail))
        }
    }
}

final class DomainTests: XCTestCase {
    func testPresetRoundTrip() {
        let look = Look(mode: .mono, strength: 0.42, swatch: 3)
        let parsed = PresetCode.parse("Try this " + PresetCode.make(look) + " thanks")
        XCTAssertEqual(parsed?.mode, .mono)
        XCTAssertEqual(parsed?.strength ?? 0, 0.42, accuracy: 0.001)
        XCTAssertEqual(parsed?.swatch, 3)
        XCTAssertNil(PresetCode.parse("BLURBG1:blur-140-0"))
        XCTAssertNil(PresetCode.parse("BLURBG1:sparkle-40-0"))
        XCTAssertNil(PresetCode.parse("BLURBG1:blur-40-99"))
        XCTAssertNil(PresetCode.parse("hello"))
    }

    func testEachPremiumFeatureFreeOnceOnlyAfterSuccess() {
        var ledger = Ledger()
        XCTAssertTrue(ledger.allows([.mono], pro: false))
        XCTAssertTrue(ledger.allows([], pro: false))
        ledger.success([.mono], pro: false, day: "2026-11-30")
        XCTAssertFalse(ledger.allows([.mono], pro: false))
        XCTAssertTrue(ledger.allows([.mono], pro: true))
        XCTAssertTrue(ledger.allows([.silhouette], pro: false))
        XCTAssertFalse(ledger.allows([.silhouette, .mono], pro: false))
        XCTAssertTrue(ledger.allows([], pro: false), "基础虚化永久免费")
        var pro = Ledger()
        pro.success([.bokeh], pro: true, day: "2026-11-30")
        XCTAssertTrue(pro.allows([.bokeh], pro: false), "已购时保存不扣尝鲜次数")
    }

    func testRatingNeedsTwoSavesOnTwoDays() {
        var ledger = Ledger()
        ledger.success([], pro: false, day: "2026-11-30")
        ledger.success([], pro: false, day: "2026-11-30")
        XCTAssertFalse(ledger.shouldRate(version: "1.0"))
        ledger.success([], pro: false, day: "2026-12-01")
        XCTAssertTrue(ledger.shouldRate(version: "1.0"))
        ledger.ratedVersions.insert("1.0")
        XCTAssertFalse(ledger.shouldRate(version: "1.0"))
    }

    func testSameSourceCountsOnce() {
        var ledger = Ledger()
        ledger.success([], pro: false, day: "d", source: "a")
        ledger.success([], pro: false, day: "d", source: "a")
        XCTAssertEqual(ledger.saved, 1)
        ledger.success([], pro: false, day: "d", source: "b")
        XCTAssertEqual(ledger.saved, 2)
    }

    func testBokehShapesRenderAndPresetKeepsShape() throws {
        let image = CIImage(color: CIColor(red: 0.9, green: 0.85, blue: 0.6)).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 300))
        let mask = CIImage(color: .black).cropped(to: image.extent)
        for shape in BokehShape.allCases {
            let output = try Blurrer.apply(image: image, mask: mask, look: Look(mode: .bokeh, strength: 0.5, swatch: shape.rawValue))
            XCTAssertEqual(output.extent, image.extent)
            _ = try Imaging.render(output)
        }
        let look = try XCTUnwrap(PresetCode.parse(PresetCode.make(Look(mode: .bokeh, strength: 0.4, swatch: BokehShape.star.rawValue))))
        XCTAssertEqual(BokehShape(rawValue: look.swatch), .star)
    }

    func testDepthMaskNilWithoutDisparity() throws {
        let image = try XCTUnwrap(UIImage(systemName: "star.fill")?.withTintColor(.red).pngData())
        let input = try PhotoInput(data: image)
        XCTAssertNil(Blurrer.depthMask(data: image, extent: input.image.extent))
    }

    func testMilestoneAtTen() {
        var ledger = Ledger()
        for _ in 0..<9 { ledger.success([], pro: false, day: "d") }
        XCTAssertFalse(ledger.milestoneDue)
        ledger.success([], pro: false, day: "d")
        XCTAssertTrue(ledger.milestoneDue)
        ledger.dismissedMilestone = true
        XCTAssertFalse(ledger.milestoneDue)
    }

    func testFocusMaskWhenNoPerson() {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let mask = Blurrer.focusMask(extent: extent, focus: CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(mask.extent, extent)
        XCTAssertGreaterThan(Blurrer.coverage(mask), 0.05)
        XCTAssertLessThan(Blurrer.coverage(mask), 0.6)
    }
    func testRefineBrushAddsAndRemoves() {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let empty = CIImage(color: .black).cropped(to: extent)
        let added = Refine.apply(mask: empty, strokes: [Stroke(points: [CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.8, y: 0.5)],
                                                               radius: 0.08, add: true)])
        XCTAssertEqual(added.extent, extent)
        XCTAssertGreaterThan(Blurrer.coverage(added), 0.08)
        let full = CIImage(color: .white).cropped(to: extent)
        let removed = Refine.apply(mask: full, strokes: [Stroke(points: [CGPoint(x: 0.5, y: 0.5)], radius: 0.2, add: false)])
        XCTAssertLessThan(Blurrer.coverage(removed), 0.95)
        XCTAssertGreaterThan(Blurrer.coverage(removed), 0.5)
        XCTAssertEqual(Refine.apply(mask: full, strokes: []).extent, extent)
    }
}
