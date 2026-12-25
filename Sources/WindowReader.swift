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
    private struct Window {
        let id: CGWindowID
        let title: String
        let size: CGSize
    }

    private static let queue = DispatchQueue(label: "com.local.smile-desktop-pet.window", qos: .utility)

    static func read(
        _ evidence: WindowEvidence, of processIdentifier: pid_t, completion: @escaping (WindowReading) -> Void
    ) {
        queue.async {
            guard let window = frontWindow(of: processIdentifier) else { return completion(WindowReading()) }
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
    private static func frontWindow(of processIdentifier: pid_t) -> Window? {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        for row in rows as? [[String: Any]] ?? [] {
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
        let parts = requests(for: evidence, width: CGFloat(image.width), height: CGFloat(image.height) / pixelsPerPoint)
        let handler = VNImageRequestHandler(cgImage: image)
        // One at a time: more than two at once can block each other for good. And a part
        // that failed may hold the newest result, so the rest must not pass for it.
        do { for part in parts { try handler.perform([part]) } } catch { return "" }

        return readingOrder(parts.flatMap { part -> [(text: String, box: CGRect)] in
            let region = part.regionOfInterest
            return (part.results ?? []).compactMap { observation in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox
                return (text, CGRect(
                    x: region.minX + box.minX * region.width, y: region.minY + box.minY * region.height,
                    width: box.width * region.width, height: box.height * region.height
                ))
            }
        })
    }

    /// Vision's fast mode takes a tenth of a second for a whole window, but knows no
    /// Chinese and reads "/" as "l". The accurate mode knows both, only finds small text
    /// in small pictures, and would take over a second. So it gets the address bar or
    /// the lowest lines, where new results appear, and the fast mode gets the rest.
    /// - Parameters: the width in pixels, the height in points.
    static func requests(for evidence: WindowEvidence, width: CGFloat, height: CGFloat) -> [VNRecognizeTextRequest] {
        switch evidence {
        case .title:
            return []
        case .addressBar:
            return columns(width: width).map { request(.accurate, $0, from: height - 100, to: height, of: height) }
        case .text:
            return columns(width: width).map { request(.accurate, $0, from: 0, to: 300, of: height) }
                + (height > 280 ? [request(.fast, 0...1, from: 280, to: height, of: height)] : [])
        }
    }

    /// One column of the window, between two heights in points from its bottom.
    private static func request(
        _ level: VNRequestTextRecognitionLevel, _ column: ClosedRange<CGFloat>,
        from lower: CGFloat, to upper: CGFloat, of height: CGFloat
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
        let (bottom, top) = (max(0, lower / height), min(1, upper / height))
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

    /// One row of the window per line of text, from top to bottom, so that the last
    /// result in a terminal is the newest one. Vision's origin is at the bottom left.
    static func readingOrder(_ found: [(text: String, box: CGRect)]) -> String {
        var rows: [[(text: String, box: CGRect)]] = []
        for item in found.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first,
               abs(first.box.midY - item.box.midY) < min(first.box.height, item.box.height) / 2 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows
            .map { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
            .joined(separator: "\n")
    }
}
