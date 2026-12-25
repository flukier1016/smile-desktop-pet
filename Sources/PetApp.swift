import AppKit
import QuartzCore

private let appName = "肉鱼桌宠"

#if !PET_TESTING
@main
#endif
final class PetAppDelegate: NSObject, NSApplicationDelegate {
    private static var retainedDelegate: PetAppDelegate?
    private var controller: PetController?

    static func main() {
        let application = NSApplication.shared
        let delegate = PetAppDelegate()
        retainedDelegate = delegate
        application.delegate = delegate
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller = PetController()
        controller?.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }
}

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Everything the controller reaches outside its own objects. Tests replace it, so
/// they show no window, menu bar item, or alert, play no sound, and leave the
/// preferences of an installed copy alone.
struct PetSystem {
    var defaults = UserDefaults.standard
    var environment = PetEnvironment()
    var makeAwareness: (UserDefaults) -> AwarenessEngine = { AwarenessEngine(defaults: $0) }
    var loadSprite: () -> NSImage? = {
        Bundle.main.url(forResource: "pet", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }
    var makeStatusItem: () -> NSStatusItem? = {
        NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    }
    var show: (NSPanel) -> Void = { $0.orderFrontRegardless() }
    var hide: (NSPanel) -> Void = { $0.orderOut(nil) }
    /// Unlike the pet, the control center comes to the front of all apps.
    var present: (NSPanel) -> Void = {
        NSApp.activate(ignoringOtherApps: true)
        $0.makeKeyAndOrderFront(nil)
    }
    var ask: (NSAlert) -> NSApplication.ModalResponse = {
        NSApp.activate(ignoringOtherApps: true)
        return $0.runModal()
    }
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var playSound: (String) -> Void = {
        NSSound(contentsOfFile: "/System/Library/Sounds/\($0).aiff", byReference: true)?.play()
    }
    /// Runs by wall-clock time. A `Timer` stops while the Mac sleeps, which would
    /// keep the pet hidden or quiet long after the promised minutes.
    var schedule: (TimeInterval, DispatchWorkItem) -> Void = {
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + $0, execute: $1)
    }
}

enum PetSize: CaseIterable {
    case mini
    case standard
    case large

    static let range: ClosedRange<CGFloat> = 0.55...1.10

    var scale: CGFloat {
        switch self {
        case .mini: return 0.60
        case .standard: return 0.75
        case .large: return 1.00
        }
    }

    var title: String {
        switch self {
        case .mini: return "迷你 60%"
        case .standard: return "标准 75%"
        case .large: return "大只 100%"
        }
    }

    /// The preset in use, or nil after fine-tuning with Option and the scroll wheel.
    /// Versions before 1.5.0 stored the standard size as 0.74.
    static func matching(_ scale: CGFloat) -> PetSize? {
        allCases.first { abs($0.scale - scale) < 0.025 }
    }
}

/// Where the pet may stand. A screen can be smaller than the pet; then its left
/// and bottom edges stay visible.
enum PetPlacement {
    static func clamp(_ origin: NSPoint, size: NSSize, in visible: NSRect) -> NSPoint {
        NSPoint(
            x: max(visible.minX, min(origin.x, visible.maxX - size.width)),
            y: max(visible.minY, min(origin.y, visible.maxY - size.height))
        )
    }

    static func corner(for size: NSSize, in visible: NSRect) -> NSPoint {
        clamp(
            NSPoint(x: visible.maxX - size.width - 24, y: visible.minY + 20),
            size: size, in: visible
        )
    }

    static func stroll(for size: NSSize, in visible: NSRect) -> NSPoint {
        NSPoint(
            x: .random(in: visible.minX...max(visible.minX, visible.maxX - size.width)),
            y: .random(in: visible.minY...max(visible.minY, visible.maxY - size.height))
        )
    }
}

final class PetController: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let system: PetSystem
    private var defaults: UserDefaults { system.defaults }
    private let baseWindowSize = NSSize(width: 320, height: 430)
    private var petScale: CGFloat
    private(set) var panel: PetPanel!
    private(set) var petView: PetView!
    private(set) var statusMenu = NSMenu()
    private var statusItem: NSStatusItem?
    private(set) var idleTimer: Timer?
    private var hideWork: DispatchWorkItem?
    private var quietWork: DispatchWorkItem?
    private var quietUntil: Date?
    private var clickThrough = false
    /// Counts walks, so that the end of an old one does not stop a new one.
    private var walk = 0
    private(set) var awarenessEngine: AwarenessEngine!
    private var controlCenter: ControlCenterController?
    private let companionStore: CompanionStore
    private(set) var currentScene: PetScene = .companion
    private var lastAwarenessSnapshot: AwarenessSnapshot?

    private var isQuiet: Bool { quietUntil.map { $0 > Date() } ?? false }

    init(system: PetSystem = PetSystem()) {
        self.system = system
        companionStore = CompanionStore(defaults: system.defaults)
        let saved = CGFloat(system.defaults.double(forKey: "petScale"))
        petScale = saved.isFinite && saved > 0
            ? min(max(saved, PetSize.range.lowerBound), PetSize.range.upperBound)
            : PetSize.standard.scale
        super.init()
    }

    func start() {
        awarenessEngine = system.makeAwareness(defaults)
        makePanel()
        makeStatusItem()
        configureAwareness()
        restorePosition()
        system.show(panel)
        petView.refreshActivity()
        petView.showMessage("嗨！戳戳我，或者右键看看～", duration: 5)
        petView.celebrate(symbols: ["✨", "♥︎", "✨"], count: 10)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenLayoutChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // "今日 4/4" must not survive midnight, even with awareness off.
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(dayChanged), name: name, object: nil)
        }

        // Started behind a locked screen, the pet is not seen and must not look either.
        awarenessEngine.setSuspended(!petView.isActive)
        awarenessEngine.start()
        showFirstRunCompanionWelcomeIfNeeded()
    }

    func stop() {
        idleTimer?.invalidate()
        hideWork?.cancel()
        quietWork?.cancel()
        awarenessEngine.stop()
        NotificationCenter.default.removeObserver(self)
    }

    private func updateBackgroundActivity(_ active: Bool) {
        awarenessEngine.setSuspended(!active)
        idleTimer?.invalidate()
        idleTimer = nil
        guard active, !isQuiet else { return }
        idleTimer = Timer(timeInterval: 11, repeats: true) { [weak self] _ in
            self?.idleMoment()
        }
        idleTimer?.tolerance = 1
        if let idleTimer { RunLoop.main.add(idleTimer, forMode: .common) }
    }

    /// The system may post this from any thread.
    @objc private func dayChanged() {
        DispatchQueue.main.async { [weak self] in self?.updateMenuStates() }
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping () -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem(block: action)
        system.schedule(seconds, work)
        return work
    }

    private func makePanel() {
        let windowSize = scaledWindowSize(for: petScale)
        panel = PetPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow

        guard let image = system.loadSprite() else {
            let alert = NSAlert()
            alert.messageText = "\(appName)缺少图片资源"
            alert.informativeText = "请重新运行 build.sh。"
            _ = system.ask(alert)
            NSApp.terminate(nil)
            return
        }

        petView = PetView(
            frame: NSRect(origin: .zero, size: windowSize),
            image: image, environment: system.environment
        )
        petView.autoresizingMask = [.width, .height]
        petView.controller = self
        panel.contentView = petView
    }

    private func makeStatusItem() {
        statusItem = system.makeStatusItem()
        if let button = statusItem?.button {
            button.image = NSImage(
                systemSymbolName: "face.smiling.inverse",
                accessibilityDescription: appName
            )
            button.toolTip = appName
        }

        let menu = statusMenu
        addMenuItem("✨ 打开控制中心…", action: #selector(showControlCenter), to: menu)
        let companionItem = NSMenuItem(
            title: companionMenuTitle(),
            action: #selector(showCompanionPage),
            keyEquivalent: ""
        )
        companionItem.target = self
        companionItem.tag = 401
        menu.addItem(companionItem)
        menu.addItem(.separator())
        addMenuItem("👋 叫她回来", action: #selector(bringBack), to: menu)
        addMenuItem("💬 让她说句话", action: #selector(saySomething), to: menu)
        addSizeSubmenu(to: menu)
        addAwarenessSubmenu(to: menu)
        menu.addItem(.separator())

        let passItem = NSMenuItem(
            title: "🫥 鼠标穿透",
            action: #selector(toggleClickThrough(_:)),
            keyEquivalent: ""
        )
        passItem.target = self
        passItem.tag = 101
        menu.addItem(passItem)

        let quietItem = NSMenuItem(
            title: "😴 安静 10 分钟",
            action: #selector(toggleQuiet(_:)),
            keyEquivalent: ""
        )
        quietItem.target = self
        quietItem.tag = 102
        menu.addItem(quietItem)

        menu.addItem(.separator())
        addMenuItem("退出肉鱼桌宠", action: #selector(quit), to: menu)
        menu.delegate = self
        statusItem?.menu = menu
    }

    /// A pause that ran out or a new day may not have been announced by anything.
    func menuNeedsUpdate(_ menu: NSMenu) {
        updateMenuStates()
    }

    private func addMenuItem(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    private func companionMenuTitle() -> String {
        let progress = companionStore.snapshot()
        return "♥︎ Lv.\(progress.level) \(progress.levelTitle) · 今日 "
            + "\(progress.completedCareCount)/\(progress.careGoal)"
    }

    func contextualMenu() -> NSMenu {
        let menu = NSMenu()
        addMenuItem("✨ 打开控制中心…", action: #selector(showControlCenter), to: menu)
        let companionItem = NSMenuItem(
            title: companionMenuTitle(),
            action: #selector(showCompanionPage),
            keyEquivalent: ""
        )
        companionItem.target = self
        companionItem.tag = 401
        menu.addItem(companionItem)
        menu.addItem(.separator())
        addMenuItem("🍪 喂她一口", action: #selector(feed), to: menu)
        addMenuItem("✨ 夸夸她", action: #selector(praise), to: menu)
        addMenuItem("🔮 今日小运气", action: #selector(fortune), to: menu)
        addMenuItem("👟 出去散个步", action: #selector(takeAWalk), to: menu)
        addSizeSubmenu(to: menu)
        addAwarenessSubmenu(to: menu)
        menu.addItem(.separator())
        addMenuItem("🫣 躲 5 分钟", action: #selector(hideForFiveMinutes), to: menu)
        addMenuItem("退出", action: #selector(quit), to: menu)
        return menu
    }

    private func addSizeSubmenu(to menu: NSMenu) {
        let sizeItem = NSMenuItem(title: "↔️ 调整大小", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for (index, size) in PetSize.allCases.enumerated() {
            let item = NSMenuItem(title: size.title, action: #selector(choosePresetSize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = 201 + index
            item.representedObject = size
            item.state = PetSize.matching(petScale) == size ? .on : .off
            sizeMenu.addItem(item)
        }

        sizeMenu.addItem(.separator())
        let hint = NSMenuItem(title: "按住 Option 滚轮可微调", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        sizeMenu.addItem(hint)
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)
    }

    private func addAwarenessSubmenu(to menu: NSMenu) {
        let awarenessItem = NSMenuItem(title: "🧠 场景感知", action: nil, keyEquivalent: "")
        let awarenessMenu = NSMenu()

        let enabledItem = NSMenuItem(
            title: "自动感知",
            action: #selector(toggleAwareness(_:)),
            keyEquivalent: ""
        )
        enabledItem.target = self
        enabledItem.tag = 301
        enabledItem.state = awarenessEngine.isEnabled ? .on : .off
        awarenessMenu.addItem(enabledItem)

        let ocrItem = NSMenuItem(
            title: "本地屏幕 OCR",
            action: #selector(toggleScreenOCR(_:)),
            keyEquivalent: ""
        )
        ocrItem.target = self
        ocrItem.tag = 302
        ocrItem.state = awarenessEngine.isOCREnabled ? .on : .off
        awarenessMenu.addItem(ocrItem)

        let currentItem = NSMenuItem(
            title: "当前：\(currentScene.emoji) \(currentScene.title)",
            action: nil,
            keyEquivalent: ""
        )
        currentItem.tag = 305
        currentItem.isEnabled = false
        awarenessMenu.addItem(currentItem)

        let sourceItem = NSMenuItem(
            title: awarenessSourceMenuTitle(),
            action: nil,
            keyEquivalent: ""
        )
        sourceItem.tag = 306
        sourceItem.isEnabled = false
        awarenessMenu.addItem(sourceItem)

        awarenessMenu.addItem(.separator())
        addMenuItem("🔎 立即识别一次", action: #selector(refreshAwareness), to: awarenessMenu)

        let pauseItem = NSMenuItem(
            title: awarenessPauseTitle(),
            action: #selector(toggleAwarenessPause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        pauseItem.tag = 303
        awarenessMenu.addItem(pauseItem)

        addOCRIntervalSubmenu(to: awarenessMenu)
        addManualSceneSubmenu(to: awarenessMenu)

        awarenessMenu.addItem(.separator())
        addMenuItem("🔒 隐私与屏幕权限…", action: #selector(showAwarenessPrivacy), to: awarenessMenu)

        awarenessItem.submenu = awarenessMenu
        menu.addItem(awarenessItem)
    }

    private func addOCRIntervalSubmenu(to menu: NSMenu) {
        let intervalItem = NSMenuItem(title: "⏱ OCR 识别间隔", action: nil, keyEquivalent: "")
        let intervalMenu = NSMenu()
        let options: [(String, Selector, Int, TimeInterval)] = [
            ("灵敏 · 8 秒", #selector(setOCRIntervalFast), 311, 8),
            ("均衡 · 15 秒", #selector(setOCRIntervalBalanced), 312, 15),
            ("省电 · 30 秒", #selector(setOCRIntervalGentle), 313, 30)
        ]
        for option in options {
            let item = NSMenuItem(title: option.0, action: option.1, keyEquivalent: "")
            item.target = self
            item.tag = option.2
            item.state = abs(awarenessEngine.ocrInterval - option.3) < 0.5 ? .on : .off
            intervalMenu.addItem(item)
        }
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)
    }

    private func addManualSceneSubmenu(to menu: NSMenu) {
        let previewItem = NSMenuItem(title: "🎭 手动预览状态", action: nil, keyEquivalent: "")
        let previewMenu = NSMenu()
        addSceneGroup("工作现场", scenes: PetScene.workScenes, to: previewMenu)
        addSceneGroup("沟通与创作", scenes: PetScene.communicationScenes, to: previewMenu)
        addSceneGroup("生活与摸鱼", scenes: PetScene.lifeScenes, to: previewMenu)
        previewItem.submenu = previewMenu
        menu.addItem(previewItem)
    }

    private func addSceneGroup(_ title: String, scenes: [PetScene], to menu: NSMenu) {
        let groupItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let groupMenu = NSMenu()
        for scene in scenes {
            let item = NSMenuItem(
                title: "\(scene.emoji) \(scene.title)",
                action: #selector(previewScene(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = scene.rawValue
            groupMenu.addItem(item)
        }
        groupItem.submenu = groupMenu
        menu.addItem(groupItem)
    }

    func tapped(at point: NSPoint) {
        guard !isQuiet else {
            petView.showMessage("嘘…我在安静模式里打盹 😴", duration: 2.5)
            return
        }

        if point.y > 185 {
            pat()
        } else {
            let phrases = [
                "痒痒痒！",
                "嘿！我会反击的哦！",
                "戳一下，快乐 +1",
                "我弹回来了！",
                "今天也元气满满！"
            ]
            let update = recordCompanion(.poke)
            showInteractionMessage(
                phrases.randomElement()!,
                update: update,
                duration: 3
            )
            petView.bounce()
            system.playSound("Pop")
        }
    }

    func doubleTapped() {
        // The first click of the pair has already answered in quiet mode.
        guard !isQuiet else { return }
        celebrate()
    }

    @objc private func celebrate() {
        let update = recordCompanion(.celebrate)
        showInteractionMessage(
            "快乐加载到 100%！",
            update: update,
            duration: 3
        )
        petView.party()
        system.playSound("Glass")
    }

    func savePosition() {
        defaults.set(panel.frame.origin.x, forKey: "petX")
        defaults.set(panel.frame.origin.y, forKey: "petY")
    }

    func adjustScale(by scrollDelta: CGFloat) {
        let step = max(-0.08, min(0.08, scrollDelta * 0.012))
        guard abs(step) > 0.001 else { return }
        applyScale(petScale + step)
    }

    @objc private func choosePresetSize(_ sender: NSMenuItem) {
        guard let size = sender.representedObject as? PetSize else { return }
        applyScale(size.scale)
    }

    private func applyScale(_ requestedScale: CGFloat) {
        let newScale = min(max(requestedScale, PetSize.range.lowerBound), PetSize.range.upperBound)
        guard abs(newScale - petScale) > 0.001 else { return }

        endWalk()
        let oldFrame = panel.frame
        petScale = newScale
        let newSize = scaledWindowSize(for: newScale)
        let newOrigin = NSPoint(
            x: oldFrame.midX - newSize.width / 2,
            y: oldFrame.midY - newSize.height / 2
        )
        panel.setFrame(NSRect(origin: newOrigin, size: newSize), display: true)
        defaults.set(Double(newScale), forKey: "petScale")
        constrainToVisibleScreen()
        updateMenuStates()
        petView.showMessage("现在是 \(Int(round(newScale * 100)))% 大小～", duration: 1.6)
    }

    private func scaledWindowSize(for scale: CGFloat) -> NSSize {
        NSSize(
            width: round(baseWindowSize.width * scale),
            height: round(baseWindowSize.height * scale)
        )
    }

    private func configureAwareness() {
        petView.onActivityChange = { [weak self] active in
            self?.updateBackgroundActivity(active)
        }
        awarenessEngine.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.lastAwarenessSnapshot = snapshot
            self.updateMenuStates()
        }
        awarenessEngine.onSceneChange = { [weak self] scene in
            self?.applyScene(scene)
        }
    }

    private func setScene(_ scene: PetScene) {
        currentScene = scene
        petView.setScene(scene)
        statusItem?.button?.toolTip = "\(appName) · \(scene.title)"
        updateMenuStates()
    }

    private func applyScene(_ scene: PetScene) {
        guard currentScene != scene else { return }
        setScene(scene)

        let isPreview = awarenessEngine.selectedManualScene != nil
        guard !isQuiet, isPreview || !awarenessEngine.isInCall else { return }
        petView.showMessage(
            scene.arrivalPhrases.randomElement()!, duration: 4.5, kind: isPreview ? .answer : .chatter
        )
        switch scene.motion {
        case .panic:
            petView.wiggle()
            petView.celebrate(symbols: ["!", "⚠︎", "×"], count: 10)
        case .celebrate:
            petView.party()
        case .dance:
            petView.wiggle()
        case .busy:
            petView.bounce()
        default:
            break
        }
    }

    private var isAwarenessOverridden: Bool {
        awarenessEngine.isPaused || awarenessEngine.selectedManualScene != nil
    }

    private func awarenessPauseTitle() -> String {
        guard isAwarenessOverridden else { return "⏸ 暂停感知 30 分钟" }
        return awarenessEngine.isEnabled ? "▶️ 恢复自动切换" : "▶️ 结束预览"
    }

    /// Menus enable their items automatically, so setting `isEnabled` has no effect.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleScreenOCR(_:)):
            return awarenessEngine.isEnabled
        case #selector(setOCRIntervalFast), #selector(setOCRIntervalBalanced), #selector(setOCRIntervalGentle):
            return awarenessEngine.isEnabled && awarenessEngine.isOCREnabled
        case #selector(refreshAwareness):
            return awarenessEngine.isEnabled && !isAwarenessOverridden
        case #selector(toggleAwarenessPause):
            return awarenessEngine.isEnabled || isAwarenessOverridden
        case #selector(previewScene(_:)):
            let scene = awarenessEngine.selectedManualScene?.rawValue
            menuItem.state = scene != nil && menuItem.representedObject as? String == scene ? .on : .off
            return true
        default:
            return true
        }
    }

    private func awarenessSourceMenuTitle() -> String {
        guard awarenessEngine.selectedManualScene == nil else { return "来源：手动预览" }
        guard awarenessEngine.isEnabled else { return "来源：自动感知已关闭" }
        if awarenessEngine.isOCREnabled && !awarenessEngine.hasScreenCapturePermission {
            return "来源：OCR 等待屏幕权限"
        }
        guard let snapshot = lastAwarenessSnapshot else {
            return awarenessEngine.isOCREnabled ? "来源：等待本地 OCR" : "来源：前台 App"
        }
        let app = snapshot.appName.isEmpty ? "桌面" : snapshot.appName
        return "来源：\(snapshot.sourceLabel) · \(app)"
    }

    @objc private func toggleAwareness(_ sender: NSMenuItem) {
        setAwarenessEnabled(!awarenessEngine.isEnabled)
    }

    private func setAwarenessEnabled(_ enabled: Bool) {
        guard awarenessEngine.isEnabled != enabled else {
            updateMenuStates()
            return
        }
        // Ends a preview as well. The engine starts from here and reports only changes.
        lastAwarenessSnapshot = nil
        setScene(.companion)
        awarenessEngine.setEnabled(enabled)
        if enabled {
            petView.showMessage("自动感知启动，我会看场景变状态～", duration: 4)
        } else {
            petView.showMessage("自动感知已关闭，我只负责陪你。", duration: 4)
        }
        updateMenuStates()
    }

    @objc private func toggleScreenOCR(_ sender: NSMenuItem) {
        setScreenOCREnabled(!awarenessEngine.isOCREnabled)
    }

    private func setScreenOCREnabled(_ enabled: Bool) {
        guard awarenessEngine.isOCREnabled != enabled else {
            updateMenuStates()
            return
        }
        if !enabled {
            awarenessEngine.setOCREnabled(false)
            petView.showMessage("屏幕 OCR 已关闭，只看前台 App。", duration: 4)
            updateMenuStates()
            return
        }

        if awarenessEngine.requestScreenCapturePermission() {
            awarenessEngine.setOCREnabled(true)
            petView.showMessage("本地 OCR 开启，只识别当前窗口，不保存截图。", duration: 5)
        } else {
            // macOS often grants the permission only to a restarted app. Going to the
            // settings means yes, so recognition starts by itself after that.
            awarenessEngine.setOCREnabled(askForScreenPermission())
        }
        updateMenuStates()
    }

    @objc private func showControlCenter() {
        presentControlCenter(preferCompanionPage: false)
    }

    @objc private func showCompanionPage() {
        presentControlCenter(preferCompanionPage: true)
    }

    private func presentControlCenter(preferCompanionPage: Bool) {
        if controlCenter == nil {
            let controller = ControlCenterController()
            controller.onAwarenessChanged = { [weak self] enabled in
                self?.setAwarenessEnabled(enabled)
            }
            controller.onOCRChanged = { [weak self] enabled in
                self?.setScreenOCREnabled(enabled)
            }
            controller.onScaleChanged = { [weak self] scale in
                self?.applyScale(scale)
            }
            controller.onIntervalChanged = { [weak self] interval in
                self?.setOCRInterval(interval)
            }
            controller.onRefresh = { [weak self] in
                self?.refreshAwareness()
            }
            controller.onBringBack = { [weak self] in
                self?.bringBack()
            }
            controller.onPrivacy = { [weak self] in
                self?.showAwarenessPrivacy()
            }
            controller.onPat = { [weak self] in
                self?.pat()
            }
            controller.onFeed = { [weak self] in
                self?.feed()
            }
            controller.onPraise = { [weak self] in
                self?.praise()
            }
            controller.onFortune = { [weak self] in
                self?.fortune()
            }
            controller.onWalk = { [weak self] in
                self?.takeAWalk()
            }
            controller.onCelebrate = { [weak self] in
                self?.celebrate()
            }
            controlCenter = controller
        }
        controlCenter?.show(
            state: makeControlCenterState(),
            preferCompanionPage: preferCompanionPage,
            present: system.present
        )
    }

    func makeControlCenterState() -> ControlCenterState {
        let snapshot = lastAwarenessSnapshot
        let isPreview = awarenessEngine.selectedManualScene != nil
        let foregroundApp = isPreview ? "手动预览"
            : snapshot?.appName ?? (awarenessEngine.isEnabled ? "等待识别" : "自动感知已关闭")
        let source: String
        if isPreview || !awarenessEngine.isEnabled {
            source = "不读取前台 App"
        } else if awarenessEngine.isOCREnabled && !awarenessEngine.hasScreenCapturePermission {
            source = "OCR 等待权限"
        } else if let snapshot {
            source = snapshot.sourceLabel
        } else {
            source = awarenessEngine.isOCREnabled ? "等待本地 OCR" : "前台 App"
        }
        return ControlCenterState(
            scene: currentScene,
            appName: foregroundApp,
            source: source,
            awarenessEnabled: awarenessEngine.isEnabled,
            ocrEnabled: awarenessEngine.isOCREnabled,
            hasScreenPermission: awarenessEngine.hasScreenCapturePermission,
            isPaused: isAwarenessOverridden,
            scale: petScale,
            ocrInterval: awarenessEngine.ocrInterval,
            companion: companionStore.snapshot()
        )
    }

    private func showFirstRunCompanionWelcomeIfNeeded() {
        let key = "didShowCompanionWelcomeV140"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        _ = after(0.9) { [weak self] in
            guard let self else { return }
            self.presentControlCenter(preferCompanionPage: true)
            self.petView.showMessage(
                "以后每天来摸摸、喂食、夸夸、抽签，我会慢慢长大～",
                duration: 6
            )
            self.petView.celebrate(symbols: ["♥︎", "✨", "🌸"], count: 16)
        }
    }

    @objc private func refreshAwareness() {
        petView.showMessage("正在看看你现在忙什么…", duration: 2.5)
        awarenessEngine.readNow()
    }

    @objc private func toggleAwarenessPause() {
        if isAwarenessOverridden {
            awarenessEngine.resumeAutomatic()
            if awarenessEngine.isEnabled {
                petView.showMessage("自动切换恢复啦！", duration: 3)
            } else {
                setScene(.companion)
                petView.showMessage("预览结束，我继续陪着你。", duration: 3)
            }
        } else {
            awarenessEngine.pause(for: 30 * 60)
            petView.showMessage("暂停感知 30 分钟，当前状态先不动。", duration: 4)
        }
        updateMenuStates()
    }

    @objc private func setOCRIntervalFast() {
        setOCRInterval(8)
    }

    @objc private func setOCRIntervalBalanced() {
        setOCRInterval(15)
    }

    @objc private func setOCRIntervalGentle() {
        setOCRInterval(30)
    }

    private func setOCRInterval(_ interval: TimeInterval) {
        awarenessEngine.setOCRInterval(interval)
        petView.showMessage("OCR 识别间隔：\(Int(interval)) 秒。", duration: 3)
        updateMenuStates()
    }

    @objc private func previewScene(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let scene = PetScene(rawValue: rawValue) else {
            return
        }
        endHiding()
        awarenessEngine.preview(scene)
        updateMenuStates()
    }

    @objc private func showAwarenessPrivacy() {
        let alert = NSAlert()
        alert.messageText = "场景感知与隐私"
        alert.informativeText = """
        默认模式只读取当前前台 App 的名称，不需要屏幕权限。

        开启“本地屏幕 OCR”后，只有编程 App 和浏览器的前台窗口会被截取，在本机内存中识别文字。编程 App 包括 Codex、Claude 和 ChatGPT，浏览器只识别窗口顶部的一条。聊天、邮件、文档等其他 App 不截图。不保存截图和文字，不联网，不上传。

        你可以随时从菜单关闭 OCR，或在系统设置中撤销屏幕录制权限。
        """
        alert.addButton(withTitle: "知道了")
        alert.addButton(withTitle: "打开屏幕权限设置")
        if system.ask(alert) == .alertSecondButtonReturn {
            openScreenPermissionSettings()
        }
    }

    /// Returns whether the person went on to grant the permission.
    private func askForScreenPermission() -> Bool {
        let alert = NSAlert()
        alert.messageText = "需要屏幕录制权限"
        alert.informativeText = """
        本地 OCR 需要 macOS 的“录屏与系统录音”权限。识别只在本机完成，不保存或上传画面。

        授权后若没有立即生效，请退出并重新打开肉鱼桌宠，OCR 会自动开始。
        """
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "暂不开启")
        guard system.ask(alert) == .alertFirstButtonReturn else { return false }
        openScreenPermissionSettings()
        return true
    }

    private func openScreenPermissionSettings() {
        system.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc func idleMoment() {
        // "开会静音" means it: nothing chatters on a screen that may be shared.
        // Nor does it talk over something the person has just asked for.
        guard petView.isActive, !clickThrough, !isQuiet, currentScene != .meeting,
              !awarenessEngine.isInCall, petView.message == nil else { return }
        petView.showMessage(currentScene.idlePhrases.randomElement()!, duration: 4, kind: .chatter)
        if Int.random(in: 0...2) == 0 {
            petView.bounce()
        }
    }

    @objc func pat() {
        let phrases = [
            "嘿嘿，再摸一下～",
            "摸头成功！陪伴值上升。",
            "头发不要摸乱啦！",
            "被你抓到啦 ♥︎",
            "今日份摸摸收到～"
        ]
        let update = recordCompanion(.pat)
        showInteractionMessage(
            phrases.randomElement()!,
            update: update,
            duration: 3.6
        )
        petView.patReaction()
        system.playSound("Pop")
    }

    @objc func feed() {
        let foods = ["🍪", "🍓", "🍡", "🥟", "🍰"]
        let food = foods.randomElement()!
        let update = recordCompanion(.feed)
        showInteractionMessage(
            "\(food) 嗷呜！这口算你的～",
            update: update,
            duration: 3.8
        )
        petView.feed(with: food)
        system.playSound("Tink")
    }

    @objc func praise() {
        let phrases = [
            "你眼光真好！✨",
            "被夸得要飘起来了～",
            "嘿嘿，我也觉得我超可爱！",
            "这句我先收藏了 ♥︎"
        ]
        let update = recordCompanion(.praise)
        showInteractionMessage(
            phrases.randomElement()!,
            update: update,
            duration: 3.8
        )
        petView.celebrate(symbols: ["♥︎", "✨", "✦"], count: 14)
        petView.wiggle()
    }

    @objc func fortune() {
        let update = recordCompanion(.fortune)
        showInteractionMessage(
            CompanionDailyContent.fortune(),
            update: update,
            duration: 6
        )
        petView.celebrate(symbols: ["✦", "☀︎", "✨"], count: 12)
    }

    @objc func takeAWalk() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let size = scaledWindowSize(for: petScale)
        let target = PetPlacement.stroll(for: size, in: screen.visibleFrame)
        let update = recordCompanion(.walk)
        showInteractionMessage(
            "出发！换个地方摸鱼～",
            update: update,
            duration: 3.5
        )
        guard !system.environment.reducesMotion() else {
            panel.setFrameOrigin(target)
            savePosition()
            return
        }
        walk += 1
        let current = walk
        petView.walking = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 1.4
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Only the whole frame can be animated. `setFrameOrigin` does nothing here.
            panel.animator().setFrame(NSRect(origin: target, size: size), display: true)
        } completionHandler: { [weak self] in
            guard let self, self.walk == current else { return }
            self.petView.walking = false
            self.savePosition()
        }
    }

    /// Whoever drags, resizes, or hides the pet takes over from its walk, which would
    /// otherwise go on moving the window and give it back its old size.
    func endWalk() {
        guard petView.walking else { return }
        walk += 1
        petView.walking = false
        // Halfway, AppKit has rounded the size as well.
        let frame = NSRect(origin: panel.frame.origin, size: scaledWindowSize(for: petScale))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(frame, display: true)
        }
        savePosition()
    }

    @discardableResult
    private func recordCompanion(_ action: CompanionAction) -> CompanionUpdate {
        endHiding()
        let update = companionStore.record(action)
        updateMenuStates()
        return update
    }

    private func showInteractionMessage(
        _ regularMessage: String,
        update: CompanionUpdate,
        duration: TimeInterval
    ) {
        var news: [PetMessage] = []
        if update.didCompleteDailyCare {
            news.append(PetMessage(text: "今日照顾全部完成！连续 \(update.after.streak) 天 🔥", duration: 5, kind: .news))
        }
        if update.didLevelUp {
            let level = "Lv.\(update.after.level) · \(update.after.levelTitle)"
            news.append(PetMessage(text: "升级啦！\(level) ✨", duration: 5, kind: .news))
        }
        if !news.isEmpty { petView.party() }
        // The news replaces small talk, but a fortune is what the person asked for.
        if news.isEmpty || update.action == .fortune {
            let progress = update.isFirstCareToday
                ? "  今日 \(update.after.completedCareCount)/\(update.after.careGoal) ✓" : ""
            news.insert(PetMessage(text: regularMessage + progress, duration: duration), at: 0)
        }
        petView.showMessages(news)
    }

    @objc func hideForFiveMinutes() {
        hideWork?.cancel()
        endWalk()
        system.hide(panel)
        petView.refreshActivity()
        hideWork = after(300) { [weak self] in
            guard let self else { return }
            self.endHiding()
            self.petView.showMessage("我回来啦！", duration: 3)
            self.petView.bounce()
        }
    }

    /// Ends "躲 5 分钟" and puts the pet back where it was.
    private func endHiding() {
        guard let work = hideWork else { return }
        work.cancel()
        hideWork = nil
        constrainToVisibleScreen()
        showPet()
    }

    private func showPet() {
        system.show(panel)
        petView.refreshActivity()
    }

    @objc func bringBack() {
        hideWork?.cancel()
        hideWork = nil
        endWalk()
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: {
            NSMouseInRect(mouseLocation, $0.frame, false)
        }) ?? NSScreen.main
        if let visible = targetScreen?.visibleFrame {
            panel.setFrameOrigin(PetPlacement.corner(for: panel.frame.size, in: visible))
            savePosition()
        }
        showPet()
        petView.showMessage("我回来啦！", duration: 3)
        petView.bounce()
    }

    @objc func saySomething() {
        endHiding()
        showPet()
        petView.showMessage(currentScene.idlePhrases.randomElement()!, duration: 4)
        petView.wiggle()
    }

    @objc private func toggleClickThrough(_ sender: NSMenuItem) {
        clickThrough.toggle()
        panel.ignoresMouseEvents = clickThrough
        updateMenuStates()
        if clickThrough {
            petView.showMessage("穿透模式开启，从菜单栏把我叫回来～", duration: 4)
        } else {
            petView.showMessage("又可以戳我啦！", duration: 3)
        }
    }

    @objc private func toggleQuiet(_ sender: NSMenuItem) {
        if isQuiet {
            endQuiet()
            petView.showMessage("睡醒啦！继续营业～", duration: 3)
        } else {
            quietUntil = Date().addingTimeInterval(600)
            quietWork = after(600) { [weak self] in self?.endQuiet() }
            petView.isQuiet = true
            updateBackgroundActivity(petView.isActive)
            updateMenuStates()
            petView.showMessage("安静模式开启，十分钟后见～", duration: 4)
        }
    }

    private func endQuiet() {
        quietWork?.cancel()
        quietWork = nil
        quietUntil = nil
        petView.isQuiet = false
        updateBackgroundActivity(petView.isActive)
        updateMenuStates()
    }

    private func updateMenuStates() {
        let menu = statusMenu
        findMenuItem(tag: 101, in: menu)?.state = clickThrough ? .on : .off
        findMenuItem(tag: 102, in: menu)?.state = isQuiet ? .on : .off
        for (index, size) in PetSize.allCases.enumerated() {
            findMenuItem(tag: 201 + index, in: menu)?.state = PetSize.matching(petScale) == size ? .on : .off
        }
        findMenuItem(tag: 301, in: menu)?.state = awarenessEngine.isEnabled ? .on : .off
        findMenuItem(tag: 302, in: menu)?.state = awarenessEngine.isOCREnabled ? .on : .off
        findMenuItem(tag: 305, in: menu)?.title = "当前：\(currentScene.emoji) \(currentScene.title)"
        findMenuItem(tag: 306, in: menu)?.title = awarenessSourceMenuTitle()
        findMenuItem(tag: 303, in: menu)?.title = awarenessPauseTitle()
        findMenuItem(tag: 311, in: menu)?.state = abs(awarenessEngine.ocrInterval - 8) < 0.5 ? .on : .off
        findMenuItem(tag: 312, in: menu)?.state = abs(awarenessEngine.ocrInterval - 15) < 0.5 ? .on : .off
        findMenuItem(tag: 313, in: menu)?.state = abs(awarenessEngine.ocrInterval - 30) < 0.5 ? .on : .off
        findMenuItem(tag: 401, in: menu)?.title = companionMenuTitle()
        controlCenter?.update(makeControlCenterState())
    }

    private func findMenuItem(tag: Int, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.tag == tag {
                return item
            }
            if let submenu = item.submenu,
               let match = findMenuItem(tag: tag, in: submenu) {
                return match
            }
        }
        return nil
    }

    @objc private func screenLayoutChanged() {
        constrainToVisibleScreen()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func restorePosition() {
        guard let screen = NSScreen.main else { return }
        let saved = NSPoint(x: defaults.double(forKey: "petX"), y: defaults.double(forKey: "petY"))
        // AppKit raises an exception for NaN and for places far beyond any screen.
        let isUsable = defaults.object(forKey: "petX") != nil && abs(saved.x) < 100_000 && abs(saved.y) < 100_000
        panel.setFrameOrigin(
            isUsable ? saved : PetPlacement.corner(for: panel.frame.size, in: screen.visibleFrame)
        )
        constrainToVisibleScreen()
    }

    private func constrainToVisibleScreen() {
        endWalk()
        let screen = panel.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrameOrigin(PetPlacement.clamp(panel.frame.origin, size: panel.frame.size, in: visible))
        savePosition()
    }
}
