import AppKit
import Vision

/// Reads drawn windows with the real recognizer. Nothing on the person's screen is
/// captured, so what stays untested is the capture itself.
enum WindowReaderTests {
    static func run() {
        rows()
        columns()
        parts()
        newestResultWins()
        addressBar()
    }

    private static func rows() {
        func item(_ text: String, x: CGFloat, y: CGFloat) -> (text: String, box: CGRect) {
            (text, CGRect(x: x, y: y, width: 0.2, height: 0.02))
        }
        expectEqual(WindowReader.readingOrder([
            item("Build succeeded", x: 0.1, y: 0.10), item("5 passed", x: 0.6, y: 0.502),
            item("Build failed", x: 0.1, y: 0.90), item("1 failed", x: 0.1, y: 0.498)
        ]), "Build failed\n1 failed 5 passed\nBuild succeeded", "Rows from top to bottom, words from left to right")
        expectEqual(WindowReader.readingOrder([]), "", "An empty window")
    }

    private static func columns() {
        for width in [CGFloat(320), 1600, 1601, 3024, 5120] {
            let columns = WindowReader.columns(width: width)
            expectEqual(columns.first?.lowerBound, 0, "\(width): the left edge")
            expect(abs(columns.last!.upperBound - 1) < 0.0001, "\(width): the right edge")
            expect(columns.allSatisfy { ($0.upperBound - $0.lowerBound) * width <= 1600.5 }, "\(width): small enough to read")
            for (left, right) in zip(columns, columns.dropFirst()) {
                expect((left.upperBound - right.lowerBound) * width >= 399, "\(width): no word may be cut in both columns")
            }
        }
    }

    private static func parts() {
        for height in [CGFloat(120), 280, 281, 300, 900] {
            for evidence in [WindowEvidence.addressBar, .text] {
                let parts = WindowReader.requests(for: evidence, width: 3024, height: height)
                let name = "\(evidence) of a window \(Int(height)) points high"
                expect(!parts.isEmpty, "\(name) must be read")
                for part in parts {
                    let region = part.regionOfInterest
                    expect(!region.isEmpty && CGRect(x: 0, y: 0, width: 1, height: 1).insetBy(dx: -0.0001, dy: -0.0001).contains(region),
                        "\(name): \(region) must lie in the window")
                    guard part.recognitionLevel == .accurate else { continue }
                    expectEqual(part.revision, VNRecognizeTextRequestRevision2, "\(name): revision 3 finds nothing on macOS 27")
                    let known = (try? part.supportedRecognitionLanguages()) ?? []
                    expect(part.recognitionLanguages.allSatisfy(known.contains), "\(name): \(part.recognitionLanguages) must be known")
                }
                let edges = parts.map(\.regionOfInterest).sorted { $0.minY < $1.minY }
                expect(abs(edges.last!.maxY - 1) < 0.0001, "\(name): up to the top")
                guard evidence == .text else { continue }
                expectEqual(edges.first!.minY, 0, "\(name): down to the newest line")
                expect(zip(edges, edges.dropFirst()).allSatisfy { $0.maxY >= $1.minY }, "\(name): without a gap")
            }
        }
        expect(WindowReader.requests(for: .title, width: 3024, height: 900).isEmpty, "A title needs no recognition")
    }

    private static func newestResultWins() {
        let results: [(line: String, scene: PetScene, size: NSSize)] = [
            ("构建失败", .debugging, NSSize(width: 1512, height: 900)),
            ("Tests: 12 passed, 12 total", .success, NSSize(width: 800, height: 500))
        ]
        for result in results {
            let image = window(result.size) { height in
                let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
                let older = result.scene == .success ? "Build failed with 2 errors" : "Build succeeded"
                let log = ["cc -O2 -c src/layer.c -o build/layer.o", "正在编译视图控制器，请稍候", "[ 42%] Building main.cpp.o"]
                for row in 0..<Int((height - 40) / 17) {
                    let line = row == 0 ? result.line : row == 6 ? older : log[row % log.count]
                    draw(line, at: NSPoint(x: 10, y: 8 + CGFloat(row) * 17), font)
                }
            }
            expectEqual(scene(of: "终端", "com.apple.Terminal", image, height: result.size.height, .text), result.scene,
                "“\(result.line)” in the last line of a \(Int(result.size.width)) point window")
        }
    }

    private static func addressBar() {
        let size = NSSize(width: 1512, height: 900)
        let image = window(size) { height in
            draw("www.bilibili.com/video/BV1xx411c7mD", at: NSPoint(x: 156, y: height - 72), .systemFont(ofSize: 14))
            draw("More on arxiv.org and taobao.com", at: NSPoint(x: 60, y: height - 160), .systemFont(ofSize: 15))
        }
        expectEqual(scene(of: "Safari浏览器", "com.apple.Safari", image, height: size.height, .addressBar), .entertainment,
            "The address decides, not a link on the page")
        let page = window(size) { draw("More on arxiv.org", at: NSPoint(x: 60, y: $0 - 160), .systemFont(ofSize: 15)) }
        expectEqual(WindowReader.text(in: page, pixelsPerPoint: 2, for: .addressBar), "", "The page itself must not be read")
        expectEqual(WindowReader.text(in: page, pixelsPerPoint: 2, for: .title), "", "A title needs no recognition")
    }

    private static func scene(
        of app: String, _ bundle: String, _ image: CGImage, height: CGFloat, _ evidence: WindowEvidence
    ) -> PetScene {
        AwarenessClassifier.classify(
            appName: app, bundleIdentifier: bundle, windowTitle: "",
            ocrText: WindowReader.text(in: image, pixelsPerPoint: CGFloat(image.height) / height, for: evidence),
            idleSeconds: 0, activeDuration: 0, hour: 12
        )
    }

    /// A dark window at two pixels per point, as it is captured.
    private static func window(_ size: NSSize, content: (CGFloat) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor(white: 0.12, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        content(size.height)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }

    private static func draw(_ text: String, at point: NSPoint, _ font: NSFont) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: NSColor(white: 0.9, alpha: 1)])
    }
}
