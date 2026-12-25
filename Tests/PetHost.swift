import AppKit

/// Drives the real controller through its menu. `PetSystem` keeps the panel, the
/// menu bar item, alerts, sounds, and preferences away from the person's Mac.
/// The closures keep the host alive on purpose; the process ends right after.
final class PetHost {
    let defaults = InMemoryDefaults()
    var visible = false
    var showsImmediately = true
    var reducesMotion = false
    var permission = false
    var application: ForegroundApp?
    /// In the morning, because the pet has other things to say at night.
    var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
    /// How often the app in front and its window were looked at.
    private(set) var looks = (app: 0, window: 0)
    var answer = NSApplication.ModalResponse.alertSecondButtonReturn
    var opened: [URL] = []
    var sounds: [String] = []
    var alerts: [String] = []
    /// What VoiceOver was told.
    var announced: [String] = []
    /// The control center, once for each time it came to the front.
    var presented: [NSPanel] = []
    var scheduled: [(delay: TimeInterval, work: DispatchWorkItem)] = []
    private(set) var controller: PetController!

    init(sprite: NSImage, configure: (PetHost) -> Void = { _ in }) {
        defaults.set(true, forKey: "didShowCompanionWelcomeV140")
        configure(self)
        controller = PetController(system: PetSystem(
            defaults: defaults,
            environment: PetEnvironment(
                isVisible: { _ in self.visible },
                reducesMotion: { self.reducesMotion },
                isLowPower: { false },
                announce: { text, _ in self.announced.append(text) }
            ),
            makeAwareness: { defaults in
                AwarenessEngine(
                    defaults: defaults,
                    applicationProvider: { self.looks.app += 1; return self.application },
                    permissionCheck: { self.permission },
                    permissionRequest: { self.permission },
                    idleTimeProvider: { 1 }, isLowPower: { false },
                    reader: { _, _, done in self.looks.window += 1; done(WindowReading()) },
                    now: { self.time }
                )
            },
            loadSprite: { sprite },
            makeStatusItem: { nil },
            show: { _ in if self.showsImmediately { self.visible = true } },
            hide: { _ in self.visible = false },
            present: { self.presented.append($0) },
            ask: { alert in
                self.alerts.append(alert.messageText)
                return self.answer
            },
            open: { self.opened.append($0) },
            playSound: { self.sounds.append($0) },
            schedule: { self.scheduled.append(($0, $1)) }
        ))
        controller.start()
    }

    /// Brings an app to the front and lets the pet notice.
    func open(_ app: ForegroundApp?, after seconds: TimeInterval = 15) {
        application = app
        time += seconds
        controller.awarenessEngine.refreshNow()
    }

    /// All lines that the bubble still shows, one after the other.
    func remainingLines() -> [String] {
        var lines: [String] = []
        while let line = controller.petView.message {
            lines.append(line)
            controller.petView.messageTimer!.fire()
        }
        return lines
    }

    var experience: Int { defaults.integer(forKey: "companion.totalExperience") }

    var particles: Int {
        let stage = controller.petView.layer!.sublayers!.first { $0.name == "stage" }!
        return stage.sublayers!.first { $0.name == "particles" }!.sublayers?.count ?? 0
    }

    /// The pose of the pet at a moment of a reaction. The clock of its layer stands
    /// still meanwhile, so the answer does not depend on the speed of the Mac.
    func pose(_ seconds: CFTimeInterval, into reaction: () -> Void) -> (turn: CGFloat, lift: CGFloat) {
        let stage = controller.petView.layer!.sublayers!.first { $0.name == "stage" }!
        let layer = stage.sublayers!.first { $0.name == "motion" }!.sublayers!.first!
        layer.removeAllAnimations()
        (layer.speed, layer.timeOffset) = (0, 1)
        CATransaction.flush()
        reaction()
        CATransaction.flush()
        layer.timeOffset = 1 + seconds
        CATransaction.flush()
        let transform = layer.presentation()?.transform ?? CATransform3DIdentity
        layer.removeAllAnimations()
        (layer.speed, layer.timeOffset) = (1, 0)
        return (abs(atan2(transform.m12, transform.m11)) * 180 / .pi, transform.m42)
    }

    func item(where matches: (NSMenuItem) -> Bool, in menu: NSMenu? = nil) -> (NSMenu, NSMenuItem)? {
        let menu = menu ?? controller.statusMenu
        for item in menu.items {
            if matches(item) { return (menu, item) }
            if let submenu = item.submenu, let found = self.item(where: matches, in: submenu) { return found }
        }
        return nil
    }

    /// What the person sees: AppKit validates the menu before it opens.
    func isEnabled(_ tag: Int) -> Bool {
        let (menu, item) = self.item(where: { $0.tag == tag })!
        menu.update()
        return item.isEnabled
    }

    func title(_ tag: Int) -> String { item(where: { $0.tag == tag })!.1.title }
    func isOn(_ tag: Int) -> Bool { item(where: { $0.tag == tag })!.1.state == .on }

    func choose(_ tag: Int) { choose { $0.tag == tag } }
    func choose(where matches: (NSMenuItem) -> Bool) {
        let (menu, item) = self.item(where: matches)!
        menu.performActionForItem(at: menu.index(of: item))
    }
    func preview(_ scene: PetScene) { choose { $0.representedObject as? String == scene.rawValue } }
}

/// Items of the menu.
enum Tag {
    static let passThrough = 101, quiet = 102, mini = 201, standard = 202, large = 203
    static let awareness = 301, ocr = 302, pause = 303, scene = 305, source = 306, fastOCR = 311, companion = 401
}

extension ForegroundApp {
    static let mail = ForegroundApp(name: "邮件", bundleIdentifier: "com.apple.mail", processIdentifier: 13)
    static let music = ForegroundApp(name: "音乐", bundleIdentifier: "com.apple.Music", processIdentifier: 12)
    static let zoom = ForegroundApp(name: "zoom.us", bundleIdentifier: "us.zoom.xos", processIdentifier: 14)
    static let keynote = ForegroundApp(name: "Keynote讲演", bundleIdentifier: "com.apple.Keynote", processIdentifier: 15)
}
