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

    private static func all<View: NSView>(_ type: View.Type, in root: NSView) -> [View] {
        [root as? View].compactMap { $0 } + root.subviews.flatMap { all(type, in: $0) }
    }

    /// Tab must reach every control. AppKit skips those on the page that is not open.
    private static func keyboard(_ panel: NSPanel) {
        var reached: [NSView] = []
        var next = panel.initialFirstResponder
        while let view = next, !reached.contains(view) {
            reached.append(view)
            next = view.nextKeyView
        }
        let controls = all(NSButton.self, in: panel.contentView!) as [NSControl] + all(NSSegmentedControl.self, in: panel.contentView!)
        expect(controls.count > 10, "The control center has two pages of controls")
        for control in controls {
            let name = (control as? NSButton)?.title ?? control.accessibilityLabel() ?? ""
            expect(!name.isEmpty, "VoiceOver must have a name for \(control)")
            expect(reached.contains(control), "Tab must reach “\(name)”")
        }
    }

    /// The window lets the desktop shine through, so this assumes a medium background.
    private static func legibility(_ panel: NSPanel, _ center: ControlCenterController) {
        typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat)
        func over(_ color: NSColor?, _ base: RGB) -> RGB {
            guard let color = color?.usingColorSpace(.sRGB) else { return base }
            let alpha = color.alphaComponent
            return (color.redComponent * alpha + base.red * (1 - alpha), color.greenComponent * alpha + base.green * (1 - alpha),
                    color.blueComponent * alpha + base.blue * (1 - alpha))
        }
        func luminance(_ color: RGB) -> CGFloat {
            func linear(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
        }
        for (name, base) in [(NSAppearance.Name.aqua, CGFloat(0.90)), (.darkAqua, 0.20)] {
            panel.appearance = NSAppearance(named: name)
            for current in [state(), state(ocr: true, permission: true), state(scene: .debugging, ocr: true)] {
                center.update(current, force: true)
                for label in all(NSTextField.self, in: panel.contentView!)
                where label.stringValue.unicodeScalars.contains(where: { $0.properties.isAlphabetic }) {
                    var ratio: CGFloat = 0
                    label.effectiveAppearance.performAsCurrentDrawingAppearance {
                        var surfaces: [NSView] = []
                        var parent = label.superview
                        while let view = parent { surfaces.insert(view, at: 0); parent = view.superview }
                        var color = (red: base, green: base, blue: base)
                        for surface in surfaces where surface.wantsUpdateLayer {
                            surface.updateLayer()
                            color = over(surface.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)), color)
                        }
                        let (text, back) = (luminance(over(label.textColor, color)), luminance(color))
                        ratio = (max(text, back) + 0.05) / (min(text, back) + 0.05)
                    }
                    expect(ratio >= 4.5, "“\(label.stringValue)” has a contrast of \(ratio) in \(name.rawValue)")
                }
            }
        }
        panel.appearance = nil
    }

    static func run() {
        let center = ControlCenterController()
        var current = state()
        let panel = center.prepare(state: current)
        let root = panel.contentView!
        let bar = find(NSView.self, in: root) { $0.accessibilityRole() == .progressIndicator }!
        expectEqual(bar.accessibilityValue() as? String, "0%", "VoiceOver must read an empty progress bar")
        keyboard(panel)
        legibility(panel, center)
        center.update(current, force: true)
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
