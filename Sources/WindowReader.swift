import AppKit
import ScreenCaptureKit
import Vision

/// What the front window can add to the name of its app.
enum WindowEvidence {
    /// No picture is taken for this one.
    case title
    /// The title and the strip at the top where a browser shows the address.
    case addressBar
    /// The title and all text, for the newest build or test result.
    case text
}

struct WindowReading {
    var title = ""
    var text = ""
    var isEmpty: Bool { title.isEmpty && text.isEmpty }
}

/// Reads the frontmost window of one app. The picture and its words stay in memory
/// and are gone as soon as the pet has looked at them.
enum WindowReader {
    struct Window: Equatable {
        let id: CGWindowID
        let title: String
        let size: CGSize
    }

    private static let queue = DispatchQueue(label: "com.local.smile-desktop-pet.window", qos: .utility)

    /// The last two arguments ask the system. Tests answer in its place.
    static func read(
        _ evidence: WindowEvidence, of processIdentifier: pid_t,
        windows: @escaping () -> [[String: Any]] = WindowReader.windowsOnScreen,
        capture: @escaping (Window, @escaping (CGImage?) -> Void) -> Void = WindowReader.capture,
        completion: @escaping (WindowReading) -> Void
    ) {
        queue.async {
            guard let window = frontWindow(of: processIdentifier, in: windows()) else { return completion(WindowReading()) }
            guard evidence != .title else { return completion(WindowReading(title: window.title)) }
            capture(window) { image in
                queue.async {
                    let text = autoreleasepool {
                        image.map { Self.text(in: $0, pixelsPerPoint: CGFloat($0.height) / window.size.height, for: evidence) }
                    }
                    completion(WindowReading(title: window.title, text: text ?? ""))
                }
            }
        }
    }

    // MARK: - Window

    /// The system lists windows from front to back.
    private static func windowsOnScreen() -> [[String: Any]] {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return rows as? [[String: Any]] ?? []
    }

    static func frontWindow(of processIdentifier: pid_t, in rows: [[String: Any]]) -> Window? {
        for row in rows {
            guard row[kCGWindowOwnerPID as String] as? pid_t == processIdentifier,
                  row[kCGWindowLayer as String] as? Int == 0,
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = (row[kCGWindowBounds as String] as? NSDictionary).flatMap({
                      CGRect(dictionaryRepresentation: $0 as CFDictionary)
                  }),
                  bounds.width >= 160, bounds.height >= 120 else { continue }
            return Window(id: id, title: row[kCGWindowName as String] as? String ?? "", size: bounds.size)
        }
        return nil
    }

    private static func capture(_ window: Window, completion: @escaping (CGImage?) -> Void) {
        guard #available(macOS 14.0, *) else {
            return completion(CGWindowListCreateImage(
                .null, .optionIncludingWindow, window.id, [.bestResolution, .boundsIgnoreFraming]
            ))
        }
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
            guard let target = content?.windows.first(where: { $0.windowID == window.id }) else { return completion(nil) }
            let configuration = SCStreamConfiguration()
            // Small text needs two pixels per point, on an external display as well.
            let scale = min(2, 5120 / max(window.size.width, window.size.height))
            configuration.width = Int(window.size.width * scale)
            configuration.height = Int(window.size.height * scale)
            configuration.scalesToFit = true
            configuration.showsCursor = false
            configuration.capturesAudio = false
            SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration
            ) { image, _ in completion(image) }
        }
    }

    // MARK: - Text

    static func text(in image: CGImage, pixelsPerPoint: CGFloat, for evidence: WindowEvidence) -> String {
        let size = CGSize(width: image.width, height: image.height)
        let handler = VNImageRequestHandler(cgImage: image)
        func read(_ part: Part, order: Int) throws -> [Line] {
            try handler.perform([part.request])
            let region = part.request.regionOfInterest
            return (part.request.results ?? []).compactMap { observation in
                guard let words = observation.topCandidates(1).first else { return nil }
                func inPixels(_ box: CGRect) -> CGRect {
                    CGRect(
                        x: (region.minX + box.minX * region.width) * size.width,
                        y: (region.minY + box.minY * region.height) * size.height,
                        width: box.width * region.width * size.width, height: box.height * region.height * size.height
                    )
                }
                let box = inPixels(observation.boundingBox)
                guard part.rows.contains(box.midY / size.height) else { return nil }
                return Line(text: words.string, box: box, order: order, limit: part.limit * size.width) {
                    (try? words.boundingBox(for: $0)).map { inPixels($0.boundingBox) }
                }
            }
        }
        // One at a time: more than two at once can block each other for good. And a part
        // that failed may hold the newest result, so the rest must not pass for it.
        do {
            let parts = parts(for: evidence, width: size.width, height: size.height / pixelsPerPoint)
            var lines = try parts.enumerated().flatMap { try read($1, order: $0) }
            guard evidence == .text else { return readingOrder(lines) }
            // The Chinese model takes a slashed zero for a nine now and then, and the fast
            // mode a one for an I. The English model does neither. So it has the last word
            // on the newest lines that count failures, but not on the Chinese in them.
            lines = lines.flatMap { AwarenessClassifier.countsFailures($0.text) ? $0.languages() : [$0] }
            let counts = lines.indices.filter { AwarenessClassifier.countsFailures(lines[$0].text) }
            for index in counts.sorted(by: { lines[$0].box.midY < lines[$1].box.midY }).prefix(4).sorted(by: >) {
                let line = lines[index], again = try read(closerLook(at: line, in: size), order: line.order)
                if !again.isEmpty { lines.replaceSubrange(index...index, with: again) }
            }
            return readingOrder(lines)
        } catch { return "" }
    }

    /// A piece of the window for one request. It overlaps its neighbors, so that nothing is
    /// cut in both, and what it sees beyond the middle of the overlap is left to them.
    struct Part {
        let request: VNRecognizeTextRequest
        /// Where the next column takes over, as a part of the width.
        var limit = CGFloat.infinity
        /// As parts of the height.
        var rows: ClosedRange<CGFloat> = 0...1
    }

    /// Vision's fast mode takes a tenth of a second for a whole window, but knows no
    /// Chinese and reads "/" as "l". The accurate mode knows both, only finds small text
    /// in small pictures, and would take over a second. So it gets the address bar or
    /// the lowest lines, where new results appear, and the fast mode gets the rest.
    /// - Parameters: the width in pixels, the height in points.
    static func parts(for evidence: WindowEvidence, width: CGFloat, height: CGFloat) -> [Part] {
        let columns = Self.columns(width: width)
        func accurate(from lower: CGFloat, to upper: CGFloat, rows: ClosedRange<CGFloat> = 0...1) -> [Part] {
            columns.indices.map { index in
                let isLast = index == columns.count - 1
                return Part(
                    request: request(.accurate, columns[index], from: lower / height, to: upper / height),
                    limit: isLast ? .infinity : (columns[index].upperBound + columns[index + 1].lowerBound) / 2, rows: rows
                )
            }
        }
        switch evidence {
        case .title:
            return []
        case .addressBar:
            return accurate(from: height - 100, to: height)
        case .text:
            guard height > 280 else { return accurate(from: 0, to: height) }
            // A row right on the border may count twice, but it must not get lost.
            return accurate(from: 0, to: 300, rows: 0...min(1, 282 / height))
                + [Part(request: request(.fast, 0...1, from: 260 / height, to: 1), rows: 278 / height...1)]
        }
    }

    /// The same line for the English model. In a region without any room around the line,
    /// it finds nothing now and then.
    private static func closerLook(at line: Line, in size: CGSize) -> Part {
        let box = line.box, room = box.insetBy(dx: -box.height, dy: -box.height)
        let request = request(
            .accurate, max(0, room.minX / size.width)...min(1, room.maxX / size.width),
            from: room.minY / size.height, to: room.maxY / size.height
        )
        request.recognitionLanguages = ["en-US"]
        return Part(request: request, limit: line.limit / size.width, rows: box.minY / size.height...box.maxY / size.height)
    }

    /// Everything but the level is given as a part of the window.
    private static func request(
        _ level: VNRequestTextRecognitionLevel, _ column: ClosedRange<CGFloat>, from lower: CGFloat, to upper: CGFloat
    ) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        // On macOS 27 the accurate mode of revision 3 stalls for half a minute and then finds
        // nothing until the app restarts. Revision 2 works there and knows both languages.
        if level == .accurate, VNRecognizeTextRequest.supportedRevisions.contains(VNRecognizeTextRequestRevision2) {
            request.revision = VNRecognizeTextRequestRevision2
        }
        request.recognitionLevel = level
        request.recognitionLanguages = level == .fast ? ["en-US"] : ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0
        let (bottom, top) = (max(0, lower), min(1, upper))
        request.regionOfInterest = CGRect(
            x: column.lowerBound, y: bottom, width: column.upperBound - column.lowerBound, height: top - bottom
        )
        return request
    }

    /// Overlapping columns narrow enough for the accurate mode, as parts of the width.
    static func columns(width: CGFloat) -> [ClosedRange<CGFloat>] {
        let (column, overlap) = (CGFloat(1600), CGFloat(400))
        guard width > column else { return [0...1] }
        let last = ceil((width - column) / (column - overlap))
        return (0...Int(last)).map { index in
            let start = CGFloat(index) / last * (width - column) / width
            return start...min(1, start + column / width)
        }
    }

    // MARK: - Reading order

    /// A line that one request found, in pixels. Vision's origin is at the bottom left.
    struct Line {
        let text: String
        let box: CGRect
        /// Of two requests that see the same words, the first one is believed.
        let order: Int
        /// Words beyond it belong to the next column.
        let limit: CGFloat
        /// Where a piece of the text stands.
        let place: (Range<String.Index>) -> CGRect?

        /// The words whose middle lies behind `start` and before the limit.
        func words(from start: CGFloat) -> (text: Substring, box: CGRect)? {
            if box.minX >= start, box.maxX <= limit { return (text[...], box) }
            let words = Self.split(text).map { ($0, place($0) ?? estimate($0)) }
                .filter { $1.midX > start && $1.midX < limit }
            guard let first = words.first, let last = words.last else { return nil }
            return (text[first.0.lowerBound..<last.0.upperBound], first.1.union(last.1))
        }

        /// The Chinese in it, and what is written between, each for itself. The Chinese model
        /// writes Chinese signs in English text, too, so they only count next to a Chinese word.
        func languages() -> [Line] {
            func isWord(_ character: Character) -> Bool {
                character.isLetter || !character.isWhitespace && !Self.standsAlone(character)
            }
            func isChinese(_ index: String.Index) -> Bool {
                guard Self.standsAlone(text[index]), !text[index].isLetter else { return Self.standsAlone(text[index]) }
                let neighbors = [text[..<index].last(where: isWord), text[index...].first(where: isWord)]
                return neighbors.contains { $0.map(Self.standsAlone) ?? true }
            }
            guard text.contains(where: { Self.standsAlone($0) && $0.isLetter }) else { return [self] }
            var parts: [Range<String.Index>] = [], wasChinese = false
            for index in text.indices {
                let next = text.index(after: index), isChinese = isChinese(index)
                if let last = parts.last, text[index].isWhitespace || isChinese == wasChinese {
                    parts[parts.count - 1] = last.lowerBound..<next
                } else {
                    parts.append(index..<next)
                    wasChinese = isChinese
                }
            }
            guard parts.count > 1 else { return [self] }
            return parts.map { part in
                let words = String(text[part])
                return Line(text: words, box: place(part) ?? estimate(part), order: order, limit: limit) { range in
                    let start = text.index(part.lowerBound, offsetBy: words.distance(from: words.startIndex, to: range.lowerBound))
                    return place(start..<text.index(start, offsetBy: words.distance(from: range.lowerBound, to: range.upperBound)))
                }
            }
        }

        /// Chinese has no spaces, so there every character is a word.
        static func standsAlone(_ character: Character) -> Bool { character.unicodeScalars.first!.value >= 0x2E80 }

        private static func split(_ text: String) -> [Range<String.Index>] {
            var words: [Range<String.Index>] = [], glue = false
            for index in text.indices where !text[index].isWhitespace {
                let next = text.index(after: index), alone = standsAlone(text[index])
                if glue, !alone, let last = words.last, last.upperBound == index {
                    words[words.count - 1] = last.lowerBound..<next
                } else {
                    words.append(index..<next)
                }
                glue = !alone
            }
            return words
        }

        private func estimate(_ range: Range<String.Index>) -> CGRect {
            let width = box.width / CGFloat(max(1, text.count))
            let start = CGFloat(text.distance(from: text.startIndex, to: range.lowerBound))
            let count = CGFloat(text.distance(from: range.lowerBound, to: range.upperBound))
            return CGRect(x: box.minX + start * width, y: box.minY, width: count * width, height: box.height)
        }
    }

    /// One row of the window per line of text, from top to bottom, so that the last
    /// result in a terminal is the newest one. A tab stands for a wide gap: what is on
    /// its two sides does not belong together.
    static func readingOrder(_ lines: [Line]) -> String {
        var rows: [[Line]] = []
        for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first,
               abs(first.box.midY - line.box.midY) < min(first.box.height, line.box.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { row in
            var text = "", end = -CGFloat.infinity
            for line in row.sorted(by: { ($0.order, $0.box.minX) < ($1.order, $1.box.minX) }) {
                guard let words = line.words(from: end) else { continue }
                if let last = text.last {
                    let isChinese = Line.standsAlone(last) && words.text.first.map(Line.standsAlone) == true
                    text += words.box.minX - end >= words.box.height ? "\t" : isChinese || last.isWhitespace ? "" : " "
                }
                text += words.text
                end = words.box.maxX
            }
            return text
        }.joined(separator: "\n")
    }
}
