import AppKit

/// Builds the real panel and clicks its controls without showing it.
enum ControlCenterTests {
    static func state(
        scene: PetScene = .companion, awareness: Bool = true, ocr: Bool = false, permission: Bool = false,
        paused: Bool = false, scale: CGFloat = 0.75, interval: TimeInterval = 15,
        companion: CompanionSnapshot = CompanionStore(defaults: InMemoryDefaults()).snapshot()
    ) -> ControlCenterState {
        ControlCenterState(
            scene: scene, appName: "Codex", source: "前台 App", awarenessEnabled: awareness, ocrEnabled: ocr,
            hasScreenPermission: permission, isPaused: paused, scale: scale, ocrInterval: interval, companion: companion
        )
    }

    static func find<View: NSView>(_ type: View.Type, in root: NSView, where matches: (View) -> Bool) -> View? {
        if let view = root as? View, matches(view) { return view }
        for child in root.subviews {
            if let found = find(type, in: child, where: matches) { return found }
        }
        return nil
    }

    static func run() {
        let center = ControlCenterController()
        var current = state()
        let root = center.prepare(state: current).contentView!
        func button(_ title: String) -> NSButton { find(NSButton.self, in: root) { $0.title == title }! }
        func segments(_ first: String) -> NSSegmentedControl {
            find(NSSegmentedControl.self, in: root) { $0.label(forSegment: 0) == first }!
        }

        var requests: [Bool] = []
        center.onOCRChanged = { wanted in
            requests.append(wanted)
            center.update(current)
        }
        button("本地屏幕 OCR").performClick(nil)
        expectEqual(requests, [true], "The checkbox must ask for OCR")
        expectEqual(button("本地屏幕 OCR").state, .off, "A denied request must uncheck the box again")
        center.onOCRChanged = { wanted in
            current = state(ocr: wanted, permission: true)
            center.update(current)
        }
        button("本地屏幕 OCR").performClick(nil)
        expectEqual(button("本地屏幕 OCR").state, .on, "A granted request must keep the box checked")
        expect(segments("灵敏 8s").isEnabled, "The OCR interval must be available with OCR on")

        let sizes = segments("迷你 60%")
        expectEqual(sizes.selectedSegment, 1, "75% is the standard size")
        center.update(state(scale: 0.88))
        expectEqual(sizes.selectedSegment, -1, "A fine-tuned size must not pretend to be a preset")
        var chosen: [CGFloat] = []
        center.onScaleChanged = { chosen.append($0) }
        sizes.selectedSegment = 1
        sizes.sendAction(sizes.action, to: sizes.target)
        expectEqual(chosen, [0.75], "The standard segment must ask for exactly 75%")

        center.update(state(awareness: false))
        expect(!button("本地屏幕 OCR").isEnabled && !button("立即识别").isEnabled, "OCR and refresh need awareness")
        center.update(state(paused: true))
        expect(!button("立即识别").isEnabled, "A paused pet must not offer a refresh that does nothing")
        center.update(state())
        expect(button("立即识别").isEnabled, "Refresh must come back")
    }
}
