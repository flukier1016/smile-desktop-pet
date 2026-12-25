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
                isLowPower: { [self] in lowPower }
            )
        }
    }

    static func run(sprite: NSImage, renderDirectory: URL?) {
        let pet = autoreleasepool { exercise(sprite: sprite, renderDirectory: renderDirectory) }
        pump()
        expect(pet.value == nil, "View timers and observers must not retain a detached pet")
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
        pump(0.25)
        expect(firstCaption !== (caption.contents as! CGImage), "Caption must expire without a frame timer")

        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Locked and asleep rendering must stop")
        center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        pump()
        expectEqual(animations(in: stage), [], "Session resume must wait for sleeping screens")
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        pump()
        expect(animationCount(stage) > 0, "Motion must resume after wake")

        pet!.isQuiet = true
        expectEqual(animations(in: stage), [], "Quiet mode must stop ambient motion")
        pet!.isQuiet = false
        expect(animationCount(stage) > 0, "Ambient motion must resume after quiet mode")

        conditions.lowPower = true
        pet!.refreshActivity()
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
        pump(2)
        expect(particles.sublayers?.isEmpty != false, "Finished particle layers must be released")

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
