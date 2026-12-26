import AppKit
import QuartzCore

private final class WeakPet {
    weak var value: PetView?
    init(_ value: PetView?) { self.value = value }
}

/// Core Animation runs in a window that is never ordered in, as long as it is not
/// deferred. The pet is told that it is visible, so nothing appears on screen.
enum PetRenderingTests {
    private final class Conditions {
        var visible = true
        var reducesMotion = false
        var lowPower = false

        var environment: PetEnvironment {
            PetEnvironment(
                isVisible: { [self] _ in visible },
                reducesMotion: { [self] in reducesMotion },
                isLowPower: { [self] in lowPower },
                announce: { _, _ in }
            )
        }
    }

    static func run(sprite: NSImage, renderDirectory: URL?) {
        let pet = autoreleasepool { exercise(sprite: sprite, renderDirectory: renderDirectory) }
        pump()
        expect(pet.value == nil, "View timers and observers must not retain a detached pet")
        realWindowsCount()
    }

    /// Everything else here replaces the check for a visible window, so this one uses it.
    private static func realWindowsCount() {
        final class Window: NSPanel {
            var (shown, covered) = (true, false)
            override var isVisible: Bool { shown }
            override var occlusionState: NSWindow.OcclusionState { covered ? [] : .visible }
        }
        let window = Window(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        expect(PetEnvironment().isVisible(window), "A window in plain sight is visible")
        window.covered = true
        expect(!PetEnvironment().isVisible(window), "A covered window is not visible")
        (window.shown, window.covered) = (false, false)
        expect(!PetEnvironment().isVisible(window), "A window that was ordered out is not visible")
    }

    private static func child(_ name: String, in layer: CALayer) -> CALayer {
        guard let found = layer.sublayers?.first(where: { $0.name == name }) else {
            fatalError("Missing layer: \(name)")
        }
        return found
    }

    private static func animationCount(_ layer: CALayer) -> Int { animations(in: layer).count }

    private static func animations(in layer: CALayer) -> [String] {
        (layer.animationKeys() ?? []).map { "\(layer.name ?? "unnamed"): \($0)" }
            + (layer.sublayers ?? []).flatMap(animations)
    }

    /// Motion that goes on for as long as the pet is on the screen.
    private static func loops(in layer: CALayer) -> [CAAnimation] {
        (layer.animationKeys() ?? []).compactMap(layer.animation(forKey:)).filter { $0.repeatCount == .infinity }
            + (layer.sublayers ?? []).flatMap(loops)
    }

    private static func exercise(sprite: NSImage, renderDirectory: URL?) -> WeakPet {
        let conditions = Conditions()
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 237, height: 318),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        var pet: PetView? = PetView(
            frame: NSRect(origin: .zero, size: panel.frame.size),
            image: sprite, environment: conditions.environment
        )
        let weakPet = WeakPet(pet)
        pet!.autoresizingMask = [.width, .height]
        panel.contentView = pet
        pet!.layoutSubtreeIfNeeded()
        pump()
        let stage = child("stage", in: pet!.layer!)
        let motion = child("motion", in: stage)
        let texture = motion.sublayers!.first!.sublayers!.first!
        let originalTexture = texture.contents as! CGImage
        let particles = child("particles", in: stage)
        let caption = child("caption", in: stage)
        expect(pet!.isActive, "The pet must be active while its window is visible")
        expect(originalTexture.width > 0, "The sprite must be rasterized")

        pet!.showMessage("同一句话不应重复生成位图", duration: 0.2)
        let firstCaption = caption.contents as! CGImage
        pet!.showMessage("同一句话不应重复生成位图", duration: 0.2)
        expect(firstCaption === (caption.contents as! CGImage), "The same line must reuse its bitmap")
        expectEqual(pet!.accessibilityValue() as? String, "陪伴待机，同一句话不应重复生成位图", "VoiceOver must find the line")
        pet!.showMessages([])
        for scene in PetScene.allCases {
            pet!.setScene(scene)
            expect(originalTexture === (texture.contents as! CGImage), "\(scene) must reuse the sprite texture")
            expect(pet!.accessibilityValue() as? String == scene.title, "\(scene) must be announced")
        }
        pet!.setScene(.coding)
        expectEqual(child("props", in: stage).sublayers?.count, 1, "The coding prop")
        pet!.setScene(.jailWork)
        expect(child("props", in: stage).sublayers?.isEmpty != false, "Old props must disappear")
        pet!.setScene(.away)
        expect(motion.affineTransform().b < 0, "A sleepy pet must lean")
        pet!.setScene(.companion)
        expect(motion.affineTransform().isIdentity, "The companion must stand straight")

        pet!.celebrate(symbols: [], count: 20)
        pet!.celebrate(symbols: ["✨"], count: -1)
        expect(particles.sublayers?.isEmpty != false, "Empty bursts must not add particles")
        pet!.celebrate(symbols: ["✨"], count: 1000)
        pet!.celebrate(symbols: ["♥︎"], count: 1000)
        expectEqual(particles.sublayers?.count, 64, "Repeated interaction must have bounded particle memory")
        pet!.showMessage("这句话很快就会消失", duration: 0.2)
        let spoken = caption.contents as! CGImage
        expectSoon({ pet!.message == nil }, "A line must expire without a frame timer")
        expect(spoken !== (caption.contents as! CGImage), "An expired line must disappear from the screen")

        let ambient = loops(in: stage)
        expect(ambient.count > 2, "The companion must breathe and its decorations must float")
        expect(ambient.allSatisfy { $0.preferredFrameRateRange.preferred == 30 && $0.preferredFrameRateRange.maximum == 30 },
            "Slow motion needs 30 frames a second, not every refresh of a fast display")

        let window = panel.frame.size
        particles.sublayers?.forEach { $0.removeFromSuperlayer() }
        pet!.celebrate(symbols: ["✨"], count: 20)
        panel.setContentSize(NSSize(width: 320, height: 430))
        pet!.layoutSubtreeIfNeeded()
        expectEqual(particles.sublayers?.count, 20, "Resizing the pet must not end its celebration")
        expectEqual(stage.affineTransform().a, 1, "The artwork must fill the window")
        expect((texture.contents as! CGImage).width > originalTexture.width, "A bigger pet must stay sharp")
        panel.setContentSize(window)
        pet!.layoutSubtreeIfNeeded()
        expectEqual((texture.contents as! CGImage).width, originalTexture.width, "A smaller pet must not waste memory")
        let fitting = min(window.width / 320, window.height / 430)
        expect(fitting < 1 && abs(stage.affineTransform().a - fitting) < 0.001,
            "The artwork must shrink with the window, not be cut off")

        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Locked and asleep rendering must stop")
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Session resume must wait for sleeping screens")
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        expectSoon({ animationCount(stage) > 0 }, "Motion must resume after wake")

        pet!.isQuiet = true
        expectEqual(animations(in: stage), [], "Quiet mode must stop ambient motion")
        pet!.walking = true
        expect(animationCount(motion) > 0, "A walk that somebody asked for must hop even in quiet mode")
        expectEqual(animationCount(child("decorations", in: stage)), 0, "The rest must stay quiet during a walk")
        pet!.walking = false
        expectEqual(animations(in: stage), [], "Quiet mode must go on after a walk")
        pet!.isQuiet = false
        expect(animationCount(stage) > 0, "Ambient motion must resume after quiet mode")

        // The pet has to notice changes by itself.
        conditions.visible = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        pump()
        expect(!pet!.isActive, "A covered pet must stop")
        conditions.visible = true
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        pump()
        expect(pet!.isActive, "A pet in sight must go on")
        conditions.reducesMotion = true
        center.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Reduce Motion must work at once")
        conditions.reducesMotion = false
        conditions.lowPower = true
        NotificationCenter.default.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Low Power Mode must stop ambient motion")
        pet!.celebrate(symbols: ["✨"], count: 1000)
        expectEqual(particles.sublayers?.count, 16, "Low Power Mode must use fewer particles")
        conditions.lowPower = false
        conditions.reducesMotion = true
        pet!.refreshActivity()
        pet!.party()
        expectEqual(animations(in: stage), [], "Reduce Motion must stop every animation")
        expect(particles.sublayers?.isEmpty != false, "Reduce Motion must not add particles")
        conditions.reducesMotion = false
        pet!.refreshActivity()

        pet!.party()
        expectEqual(particles.sublayers?.count, 28, "A party must add its particles")
        expectSoon({ particles.sublayers?.isEmpty != false }, "Finished particle layers must be released")

        conditions.visible = false
        pet!.refreshActivity()
        expect(!pet!.isActive, "A hidden pet must be inactive")
        expectEqual(animations(in: stage), [], "Hidden windows must have no animations")
        expect(particles.sublayers?.isEmpty != false, "Hidden windows must have no particles")
        pet!.party()
        expect(particles.sublayers?.isEmpty != false, "A hidden pet must not move")
        conditions.visible = true
        pet!.refreshActivity()
        expectEqual(particles.sublayers?.count, 28, "A reaction must wait for a window that is about to appear")
        conditions.visible = false
        pet!.refreshActivity()
        pet!.party()
        pump(2.1)
        conditions.visible = true
        pet!.refreshActivity()
        expect(particles.sublayers?.isEmpty != false, "An old reaction must not play minutes later")

        if let renderDirectory { renderAllScenes(pet!, panel: panel, to: renderDirectory) }

        pet!.showMessage("释放视图时，计时器不能留下引用环", duration: 30)
        panel.contentView = nil
        pet = nil
        pump()
        panel.makeFirstResponder(nil)
        panel.close()
        return weakPet
    }

    /// Saves all 23 scenes at the three shipped sizes for visual inspection.
    private static func renderAllScenes(_ pet: PetView, panel: NSPanel, to directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scale in PetSize.allCases.map(\.scale) {
                panel.setContentSize(NSSize(width: round(320 * scale), height: round(430 * scale)))
                pet.needsLayout = true
                pet.layoutSubtreeIfNeeded()
                for scene in PetScene.allCases {
                    pet.setScene(scene)
                    try writePNG(of: pet, to: directory.appendingPathComponent(
                        "\(Int(scale * 100))-\(scene.rawValue).png"
                    ))
                }
            }
        } catch {
            expect(false, "Rendering scenes failed: \(error)")
        }
    }

    static func writePNG(of view: NSView, to url: URL) throws {
        let context = CGContext(
            data: nil, width: Int(view.bounds.width * 2), height: Int(view.bounds.height * 2),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: 2, y: 2)
        view.layer!.render(in: context)
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}
