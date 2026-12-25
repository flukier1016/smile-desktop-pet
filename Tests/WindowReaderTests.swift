import AppKit
import Vision

/// Reads drawn windows with the real recognizer. Nothing on the person's screen is
/// captured, so what stays untested is the capture itself.
enum WindowReaderTests {
    static func run() {
        whichWindow()
        rows()
        columns()
        everyWordOnce()
        parts()
        newestResultWins()
        slashedZeros()
        languages()
        mixedLines()
        englishLines()
        addressBar()
    }

    /// PRIVACY.md: only the front window of the front app, and a picture only where one is
    /// needed. The rows look like those of the system.
    private static func whichWindow() {
        func row(_ id: CGWindowID, of app: pid_t = 7, layer: Int = 0, _ title: String, width: CGFloat = 800) -> [String: Any] {
            [
                kCGWindowNumber as String: id, kCGWindowOwnerPID as String: app, kCGWindowLayer as String: layer,
                kCGWindowName as String: title,
                kCGWindowBounds as String: CGRect(x: 10, y: 20, width: width, height: 600).dictionaryRepresentation
            ]
        }
        let rows = [
            row(1, of: 9, "Another app"), row(2, layer: 25, "A menu"), row(3, "A tooltip", width: 90),
            row(4, "In front"), row(5, "Behind")
        ]
        expectEqual(
            WindowReader.frontWindow(of: 7, in: rows),
            WindowReader.Window(id: 4, title: "In front", size: CGSize(width: 800, height: 600)), "The front window of the app"
        )
        expect(WindowReader.frontWindow(of: 8, in: rows) == nil, "An app without windows")

        for (evidence, pictures) in [(WindowEvidence.title, []), (.addressBar, [4]), (.text, [4])] as [(WindowEvidence, [CGWindowID])] {
            var captured: [CGWindowID] = [], reading: WindowReading?
            WindowReader.read(evidence, of: 7, windows: { rows }, capture: { window, done in
                captured.append(window.id)
                done(nil)
            }, completion: { result in DispatchQueue.main.async { reading = result } })
            expectSoon({ reading != nil }, "A reading for \(evidence)")
            expectEqual(captured, pictures, "\(evidence): what a picture is taken of")
            expectEqual(reading?.title, "In front", "\(evidence): the title")
        }
    }

    /// Text at 14.4 pixels per character, like a terminal at two pixels per point.
    private static func line(_ text: String, x: CGFloat, y: CGFloat, order: Int = 0, limit: CGFloat = .infinity) -> WindowReader.Line {
        WindowReader.Line(
            text: text, box: CGRect(x: x, y: y, width: CGFloat(text.count) * 14.4, height: 28), order: order, limit: limit,
            place: { _ in nil }
        )
    }

    private static func rows() {
        expectEqual(WindowReader.readingOrder([
            line("Build succeeded", x: 10, y: 100), line("5 passed", x: 200, y: 503), line("0 failed", x: 900, y: 497),
            line("Build failed", x: 10, y: 900), line("1 failed,", x: 60, y: 498)
        ]), "Build failed\n1 failed, 5 passed\t0 failed\nBuild succeeded", "From top to bottom, from left to right, wide gaps as tabs")
        expectEqual(WindowReader.readingOrder([]), "", "An empty window")
        expectEqual(
            WindowReader.readingOrder([line("O failed", x: 9, y: 502, order: 1), line("0 failed", x: 10, y: 500)]), "0 failed",
            "Of two readings of one line, the first request is believed"
        )
    }

    /// Two columns see the words between them. The seam must neither lose nor repeat one,
    /// or "0 tests failed out of 1" becomes "0 tests failed out of 1 failed out of 1".
    private static func everyWordOnce() {
        for text in [
            "100% tests passed, 0 tests failed out of 1", "Total: 893 checks, 0 failed",
            "test result: ok. 5 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.10s",
            "所有测试已经重新运行了一遍，没有报错，也没有需要处理的警告，可以继续合并这个分支，然后发布新的版本。"
        ] {
            // Somewhere, the edge of a column cuts through a word.
            for start in [500, 533, 566] {
                var broken: [Int] = []
                for width in stride(from: max(1602, start + text.count * 15), through: 5120, by: 7) {
                    let parts = WindowReader.parts(for: .addressBar, width: CGFloat(width), height: 100)
                    let lines = parts.enumerated().compactMap { order, part in
                        seen(text, from: CGFloat(start), by: part, order: order, width: CGFloat(width))
                    }
                    if WindowReader.readingOrder(lines) != text { broken.append(width) }
                }
                expect(broken.isEmpty, "“\(text)” from \(start) is broken in \(broken.count) widths, the first is \(broken.first ?? 0)")
            }
        }
    }

    /// The characters of a line that lie completely in one column. The columns disagree by
    /// a pixel or two about where they are, like the real ones.
    private static func seen(_ text: String, from x: CGFloat, by part: WindowReader.Part, order: Int, width: CGFloat) -> WindowReader.Line? {
        let region = part.request.regionOfInterest, shift: CGFloat = order % 2 == 0 ? 1.5 : -1.5
        func start(_ index: String.Index) -> CGFloat { x + CGFloat(text.distance(from: text.startIndex, to: index)) * 14.4 }
        let visible = text.indices.filter {
            text[$0] != " " && start($0) >= region.minX * width && start($0) + 14.4 <= region.maxX * width
        }
        guard let first = visible.first, let last = visible.last else { return nil }
        let piece = String(text[first...last])
        return WindowReader.Line(
            text: piece, box: CGRect(x: start(first) + shift, y: 40, width: CGFloat(piece.count) * 14.4, height: 28),
            order: order, limit: part.limit * width
        ) { range in
            let before = CGFloat(piece.distance(from: piece.startIndex, to: range.lowerBound))
            let count = CGFloat(piece.distance(from: range.lowerBound, to: range.upperBound))
            return CGRect(x: start(first) + shift + before * 14.4, y: 40, width: count * 14.4, height: 28)
        }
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
                let parts = WindowReader.parts(for: evidence, width: 3024, height: height)
                let name = "\(evidence) of a window \(Int(height)) points high"
                expect(!parts.isEmpty, "\(name) must be read")
                for part in parts.map(\.request) {
                    let region = part.regionOfInterest
                    expect(!region.isEmpty && CGRect(x: 0, y: 0, width: 1, height: 1).insetBy(dx: -0.0001, dy: -0.0001).contains(region),
                        "\(name): \(region) must lie in the window")
                    guard part.recognitionLevel == .accurate else { continue }
                    expectEqual(part.revision, VNRecognizeTextRequestRevision2, "\(name): revision 3 finds nothing on macOS 27")
                    let known = (try? part.supportedRecognitionLanguages()) ?? []
                    expect(part.recognitionLanguages.allSatisfy(known.contains), "\(name): \(part.recognitionLanguages) must be known")
                }
                let edges = parts.map(\.request.regionOfInterest).sorted { $0.minY < $1.minY }
                expect(abs(edges.last!.maxY - 1) < 0.0001, "\(name): up to the top")
                guard evidence == .text else { continue }
                expectEqual(edges.first!.minY, 0, "\(name): down to the newest line")
                // A row of large text that belongs to a part must not be cut at its edge.
                for part in parts {
                    let region = part.request.regionOfInterest, room = 12 / height
                    expect(part.rows.lowerBound == 0 || part.rows.lowerBound - region.minY > room, "\(name): cut at the bottom of a part")
                    expect(part.rows.upperBound == 1 || region.maxY - part.rows.upperBound > room, "\(name): cut at the top of a part")
                }
                expect((0...100).allSatisfy { row in parts.contains { $0.rows.contains(CGFloat(row) / 100) } }, "\(name): without a gap")
            }
        }
        expect(WindowReader.parts(for: .title, width: 3024, height: 900).isEmpty, "A title needs no recognition")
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

    /// SF Mono and Menlo draw a slash into the zero. In each of these windows, the model
    /// for Chinese takes it for a nine or for a letter, and everything passed.
    private static func slashedZeros() {
        let ctest = [
            "me@mac build % ctest", "Test project /Users/me/pet/build", "    Start 1: layers",
            "1/1 Test #1: layers ...........   Passed    0.02 sec", "", "100% tests passed, 0 tests failed out of 1", "",
            "Total Test time (real) =   0.03 sec", "me@mac build % "
        ]
        let rspec = [
            "me@mac pet % rspec", ".....", "", "Finished in 0.0214 seconds (files took 0.1 seconds to load)",
            "5 examples, 0 failures", "", "me@mac pet % "
        ]
        let xctest = [
            "me@mac pet % swift test", "Test Suite 'All tests' passed at 2026-12-25 10:31:07.421.",
            "     Executed 24 tests, with 0 failures (0 unexpected) in 0.531 (0.534) seconds", "me@mac pet % "
        ]
        let (small, wide) = (NSSize(width: 585, height: 320), NSSize(width: 1000, height: 260))
        for (lines, points, isDark, size) in [
            (rspec, 11, false, small), (xctest, 12, false, small), (ctest, 13, false, wide), (xctest, 13, true, wide)
        ] as [([String], CGFloat, Bool, NSSize)] {
            let image = window(size, isDark: isDark) { height in
                for (row, line) in lines.enumerated() {
                    draw(line, at: NSPoint(x: 6, y: height - 44 - CGFloat(row) * points * 1.35),
                        .monospacedSystemFont(ofSize: points, weight: .regular), white: isDark ? 0.9 : 0.05)
                }
            }
            expectEqual(scene(of: "终端", "com.apple.Terminal", image, height: size.height, .text), .success,
                "\(lines[0]) at \(Int(points)) points, \(isDark ? "dark" : "light")")
        }
    }

    /// The English model has the last word on numbers, but it makes "143*" out of "构建失败".
    private static func languages() {
        let text = "构建失败：npm 有 2 errors。"
        let line = WindowReader.Line(text: text, box: CGRect(x: 0, y: 0, width: 200, height: 28), order: 1, limit: 300) { range in
            CGRect(x: 10 * text.distance(from: text.startIndex, to: range.lowerBound), y: 0,
                width: 10 * text.distance(from: range.lowerBound, to: range.upperBound), height: 28)
        }
        let pieces = line.languages()
        expectEqual(pieces.map(\.text), ["构建失败：", "npm ", "有 ", "2 errors", "。"], "Every language for itself")
        expectEqual(pieces.map(\.box.minX), [0, 50, 90, 110, 190], "Each where it stands")
        expect(pieces.allSatisfy { $0.order == 1 && $0.limit == 300 }, "And from the same request")
        if pieces.count == 5, let errors = pieces[3].text.range(of: "errors") {
            expectEqual(pieces[3].place(errors)?.minX, 130, "The words in a piece, too")
        }
        for text in ["5 examples, 0 failures", "［ERROR］ Tests run： 5， Failures： 0", "✖ 5 problems （2 errors， 3 warnings）", "测试全部通过。", "。，"] {
            expectEqual(self.line(text, x: 0, y: 0).languages().map(\.text), [text], "One language, one piece")
        }
        for (text, pieces) in [
            ("结果：24 passed， 0 failed", ["结果：", "24 passed， 0 failed"]), ("通过（24 passed， 0 failed）", ["通过（", "24 passed， 0 failed", "）"]),
            ("（24 passed）通过", ["（", "24 passed", "）通过"]), ("0 failed，全部通过", ["0 failed", "，全部通过"])
        ] {
            expectEqual(self.line(text, x: 0, y: 0).languages().map(\.text), pieces, "Signs belong to the words around them")
        }
        expectEqual(
            WindowReader.readingOrder(self.line("还有 2 个测试失败， see errors above", x: 0, y: 0).languages()),
            "还有 2 个测试失败， see errors above", "Side by side, the pieces are the line again"
        )
    }

    /// Scripts of teams that speak Chinese put the output of a tool behind their own words.
    private static func mixedLines() {
        for (result, wanted, points) in [
            ("构建失败：npm failed with code 1", .debugging, 12), ("部署失败：failed to push some refs", .debugging, 12),
            ("测试结果：24 passed, 0 failed", .success, 12), ("所有测试通过（24 passed, 0 failed）", .success, 12),
            // Here the first reading is "Qfailures".
            ("全部通过了，0 failures", .success, 11)
        ] as [(String, PetScene, CGFloat)] {
            let lines = ["me@mac pet % ./check.sh", "正在编译视图控制器，请稍候", "Compiling module 7 of the package", result, "", "me@mac pet % "]
            let image = window(NSSize(width: 620, height: 270)) { height in
                for (row, line) in lines.enumerated() {
                    draw(line, at: NSPoint(x: 8, y: height - 60 - CGFloat(row) * points * 1.5),
                        .monospacedSystemFont(ofSize: points, weight: .regular))
                }
            }
            expectEqual(scene(of: "终端", "com.apple.Terminal", image, height: 270, .text), wanted, "“\(result)” in a terminal")
        }
    }

    /// The model for Chinese prints English signs in full width, and mistakes some letters.
    /// In each of these windows, a failure was nothing or even a success.
    private static func englishLines() {
        for (result, isMenlo, points) in [
            ("5 scenarios (1 failed, 4 passed)", false, 11), ("[ERROR] Tests run: 5, Failures: 0, Errors: 1, Skipped: 0", false, 11),
            ("=== 3 passed, 2 errors in 0.50s ===", false, 12), ("[  FAILED  ] Pet.Layers (0 ms)", true, 12),
            ("构建完成：2 errors", false, 11)
        ] as [(String, Bool, CGFloat)] {
            let lines = ["me@mac pet % ./check.sh", result, "me@mac pet % "]
            let font = isMenlo ? NSFont(name: "Menlo", size: points)! : .monospacedSystemFont(ofSize: points, weight: .regular)
            let image = window(NSSize(width: 900, height: 270)) { _ in
                for (row, line) in lines.enumerated() {
                    draw(line, at: NSPoint(x: 8, y: 60 + CGFloat(lines.count - row) * points * 1.5), font)
                }
            }
            expectEqual(scene(of: "终端", "com.apple.Terminal", image, height: 270, .text), .debugging, "“\(result)” in a terminal")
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

    /// A window at two pixels per point, as it is captured.
    private static func window(_ size: NSSize, isDark: Bool = true, content: (CGFloat) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: 2, y: 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor(white: isDark ? 0.12 : 1, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        content(size.height)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }

    private static func draw(_ text: String, at point: NSPoint, _ font: NSFont, white: CGFloat = 0.9) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: NSColor(white: white, alpha: 1)])
    }
}
