import AppKit

/// Draws the control center with sample data for the README and the website. The
/// panel is never shown, so nobody's screen, app list, or progress ends up in a
/// public picture. scripts/render-control-center.sh compiles and runs this.
@main
enum RenderControlCenter {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, let icon = NSImage(contentsOfFile: arguments[1]) else {
            fputs("Usage: render_control_center <AppIcon.icns> <output.png>\n", stderr)
            exit(64)
        }
        let application = NSApplication.shared
        application.applicationIconImage = icon
        application.appearance = NSAppearance(named: .aqua)

        let center = ControlCenterController()
        let panel = center.prepare(state: ControlCenterState(
            scene: .coding, appName: "Xcode", source: "前台 App", awarenessEnabled: true, ocrEnabled: false,
            hasScreenPermission: false, isPaused: false, scale: PetSize.standard.scale, ocrInterval: 15,
            companion: CompanionSnapshot(
                totalExperience: 72, totalInteractions: 20, level: 2, levelTitle: "熟悉同桌", levelProgress: 32.0 / 60,
                experienceInLevel: 32, experienceForNextLevel: 60, completedCareItems: [.pat, .feed, .praise],
                careGoal: 4, streak: 3
            )
        ))
        // The superview of the content is the window frame with its title bar.
        guard let window = panel.contentView?.superview,
              let picture = window.bitmapImageRepForCachingDisplay(in: window.bounds) else {
            fatalError("The panel has no frame view")
        }
        window.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        window.cacheDisplay(in: window.bounds, to: picture)

        let scale: CGFloat = 2
        let frame = NSRect(x: 56, y: 74, width: window.bounds.width, height: window.bounds.height)
        let canvas = CGContext(
            data: nil, width: Int((frame.width + 112) * scale), height: Int((frame.height + 112) * scale),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        canvas.scaleBy(x: scale, y: scale)
        let outline = CGPath(roundedRect: frame, cornerWidth: 12, cornerHeight: 12, transform: nil)
        canvas.saveGState()
        canvas.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 34 * scale, color: CGColor(gray: 0, alpha: 0.32))
        canvas.addPath(outline)
        canvas.setFillColor(CGColor(gray: 0.9, alpha: 1))
        canvas.fillPath()
        canvas.restoreGState()
        canvas.addPath(outline)
        canvas.clip()
        canvas.draw(picture.cgImage!, in: frame)

        let result = NSBitmapImageRep(cgImage: canvas.makeImage()!)
        try result.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
    }
}
