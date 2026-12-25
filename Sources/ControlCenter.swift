import AppKit

private final class CompanionProgressBar: NSView {
    var progress: Double = 0 {
        didSet {
            progress = max(0, min(1, progress))
            guard progress != oldValue else { return }
            needsDisplay = true
            setAccessibilityValue("\(Int(round(progress * 100)))%")
        }
    }

    var accentColor = NSColor.controlAccentColor {
        didSet { if !accentColor.isEqual(oldValue) { needsDisplay = true } }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityLabel("陪伴值升级进度")
        setAccessibilityValue("0%")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let track = NSBezierPath(
            roundedRect: bounds,
            xRadius: bounds.height / 2,
            yRadius: bounds.height / 2
        )
        NSColor.separatorColor.withAlphaComponent(0.28).setFill()
        track.fill()

        let fillWidth = max(
            progress > 0 ? bounds.height : 0,
            bounds.width * CGFloat(progress)
        )
        guard fillWidth > 0 else { return }
        let fillRect = NSRect(
            x: bounds.minX,
            y: bounds.minY,
            width: min(bounds.width, fillWidth),
            height: bounds.height
        )
        let fill = NSBezierPath(
            roundedRect: fillRect,
            xRadius: bounds.height / 2,
            yRadius: bounds.height / 2
        )
        accentColor.setFill()
        fill.fill()
    }
}

private extension NSColor {
    static func panel(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let (red, green, blue, alpha) =
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }
    }

    static let companionCard = panel(light: (1, 0.965, 0.91, 0.72), dark: (0.25, 0.19, 0.17, 0.92))
    static let companionText = panel(light: (0.37, 0.22, 0.20, 1), dark: (0.98, 0.87, 0.81, 1))
    /// Between `labelColor` and `secondaryLabelColor`, which is too faint for small
    /// text on the tinted cards.
    static let quietText = panel(light: (0, 0, 0, 0.64), dark: (1, 1, 1, 0.70))
    static let streakPill = panel(light: (0.86, 0.20, 0.16, 0.10), dark: (1, 0.48, 0.40, 0.24))
    static let permissionGranted = panel(light: (0.06, 0.39, 0.26, 1), dark: (0.47, 0.87, 0.67, 1))
    static let permissionMissing = panel(light: (0.58, 0.29, 0.02, 1), dark: (1, 0.77, 0.39, 1))
}

/// A rounded surface whose colors follow the appearance. A `CGColor` stored in a
/// layer keeps the light or dark variant that it was created with.
private final class SurfaceView: NSView {
    var fill: NSColor { didSet { needsDisplay = true } }
    var stroke: NSColor { didSet { needsDisplay = true } }

    init(radius: CGFloat, fill: NSColor = .clear, stroke: NSColor = .clear, strokeWidth: CGFloat = 1) {
        self.fill = fill
        self.stroke = stroke
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = strokeWidth
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = stroke.cgColor
    }

    /// Wraps a short label. A text field draws its text at the top of its frame, so
    /// it cannot be stretched into a pill itself.
    func hold(_ label: NSTextField, minimumWidth: CGFloat, height: CGFloat) {
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        let hug = widthAnchor.constraint(equalTo: label.widthAnchor, constant: 20)
        hug.priority = .defaultHigh
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            widthAnchor.constraint(greaterThanOrEqualTo: label.widthAnchor, constant: 20),
            widthAnchor.constraint(greaterThanOrEqualToConstant: minimumWidth),
            heightAnchor.constraint(equalToConstant: height),
            hug
        ])
    }
}

struct ControlCenterState: Equatable {
    let scene: PetScene
    let appName: String
    let source: String
    let awarenessEnabled: Bool
    let ocrEnabled: Bool
    let hasScreenPermission: Bool
    let isPaused: Bool
    let scale: CGFloat
    let ocrInterval: TimeInterval
    let companion: CompanionSnapshot
}

final class ControlCenterController: NSObject {
    var onAwarenessChanged: ((Bool) -> Void)?
    var onOCRChanged: ((Bool) -> Void)?
    var onScaleChanged: ((CGFloat) -> Void)?
    var onIntervalChanged: ((TimeInterval) -> Void)?
    var onRefresh: (() -> Void)?
    var onBringBack: (() -> Void)?
    var onPrivacy: (() -> Void)?
    var onPat: (() -> Void)?
    var onFeed: (() -> Void)?
    var onPraise: (() -> Void)?
    var onFortune: (() -> Void)?
    var onWalk: (() -> Void)?
    var onCelebrate: (() -> Void)?

    private var panel: NSPanel?
    private var lastState: ControlCenterState?

    var isVisible: Bool { panel?.isVisible ?? false }

    private let sceneCard = SurfaceView(radius: 18)
    private let sceneIconLabel = NSTextField(labelWithString: "🌸")
    private let sceneTitleLabel = NSTextField(labelWithString: "陪伴待机")
    private let sceneDetailLabel = NSTextField(labelWithString: "桌面 · 前台 App")
    private let statusPill = SurfaceView(radius: 10, fill: NSColor(calibratedWhite: 0.18, alpha: 0.94))
    private let statusPillLabel = NSTextField(labelWithString: "自动")

    private let pageControl = NSSegmentedControl(
        labels: ["♥︎ 陪伴", "⚙︎ 设置"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let pageHost = NSView()
    private var companionPage: NSView?
    private var settingsPage: NSView?

    private let companionCard = SurfaceView(radius: 16, fill: .companionCard)
    private let levelTitleLabel = NSTextField(labelWithString: "Lv.1 · 初见搭子")
    private let experienceLabel = NSTextField(labelWithString: "陪伴值 0 / 40")
    private let streakPill = SurfaceView(radius: 10, fill: .streakPill, strokeWidth: 0)
    private let streakLabel = NSTextField(labelWithString: "🌱 今天开始")
    private let progressBar = CompanionProgressBar()
    private let careLabel = NSTextField(labelWithString: "○ 摸摸  ○ 喂食  ○ 夸夸  ○ 抽签")
    private let companionHintLabel = NSTextField(
        wrappingLabelWithString: "每天完成四件小事，连续照顾会点亮火苗。"
    )

    private let awarenessToggle = NSButton(
        checkboxWithTitle: "自动感知场景",
        target: nil,
        action: nil
    )
    private let ocrToggle = NSButton(
        checkboxWithTitle: "本地屏幕 OCR",
        target: nil,
        action: nil
    )
    private let refreshButton = NSButton()
    private let permissionLabel = NSTextField(
        labelWithString: "默认只读取前台 App 名称"
    )
    private let scaleControl = NSSegmentedControl(
        labels: PetSize.allCases.map(\.title),
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let intervalControl = NSSegmentedControl(
        labels: ["灵敏 8s", "均衡 15s", "省电 30s"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )

    /// Builds the panel without showing it.
    @discardableResult
    func prepare(state: ControlCenterState) -> NSPanel {
        let panel = self.panel ?? buildPanel()
        self.panel = panel
        update(state, force: true)
        return panel
    }

    func show(state: ControlCenterState, preferCompanionPage: Bool = false) {
        prepare(state: state)
        if preferCompanionPage {
            pageControl.selectedSegment = 0
            updateVisiblePage()
        }
        NSApp.activate(ignoringOtherApps: true)
        if let panel {
            let mouseLocation = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: {
                NSMouseInRect(mouseLocation, $0.frame, false)
            }) ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                panel.setFrameOrigin(NSPoint(
                    x: visible.midX - panel.frame.width / 2,
                    y: visible.midY - panel.frame.height / 2
                ))
            } else {
                panel.center()
            }
        }
        panel?.makeKeyAndOrderFront(nil)
    }

    func update(_ state: ControlCenterState, force: Bool = false) {
        guard panel != nil else { return }
        // A click has already changed the control. If the app turned the request
        // down, the state is the same as before and the control must go back.
        syncControls(with: state)
        guard force || state != lastState else { return }
        lastState = state

        sceneIconLabel.stringValue = state.scene.emoji
        sceneTitleLabel.stringValue = state.scene.title
        sceneDetailLabel.stringValue = "\(state.appName) · \(state.source)"
        statusPillLabel.stringValue = state.isPaused
            ? (state.awarenessEnabled ? "已暂停" : "预览中")
            : (state.awarenessEnabled ? "自动" : "手动")
        sceneCard.setAccessibilityLabel("当前场景")
        sceneCard.setAccessibilityValue(
            "\(state.scene.title)，\(state.appName)，\(state.source)"
        )

        if state.ocrEnabled && state.hasScreenPermission {
            permissionLabel.stringValue = "✓ 当前窗口在本机识别，不保存、不上传"
            permissionLabel.textColor = .permissionGranted
        } else if state.ocrEnabled {
            permissionLabel.stringValue = "需要在系统设置中授予屏幕录制权限"
            permissionLabel.textColor = .permissionMissing
        } else {
            permissionLabel.stringValue = "默认只读取前台 App 名称，无需屏幕权限"
            permissionLabel.textColor = .quietText
        }

        let accent = state.scene.accentColor
        sceneCard.fill = accent.withAlphaComponent(0.10)
        sceneCard.stroke = accent.withAlphaComponent(0.34)
        statusPill.stroke = accent.withAlphaComponent(0.75)
        companionCard.stroke = accent.withAlphaComponent(0.30)
        progressBar.accentColor = accent

        updateCompanion(state.companion)
    }

    private func syncControls(with state: ControlCenterState) {
        awarenessToggle.state = state.awarenessEnabled ? .on : .off
        ocrToggle.state = state.ocrEnabled ? .on : .off
        ocrToggle.isEnabled = state.awarenessEnabled
        intervalControl.isEnabled = state.awarenessEnabled && state.ocrEnabled
        refreshButton.isEnabled = state.awarenessEnabled && !state.isPaused
        // No segment is selected after fine-tuning to a size between the presets.
        scaleControl.selectedSegment = PetSize.matching(state.scale)
            .flatMap(PetSize.allCases.firstIndex(of:)) ?? -1
        intervalControl.selectedSegment = nearestIntervalSegment(state.ocrInterval)
    }

    private func buildPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 456, height: 646),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "肉鱼桌宠控制中心"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.setAccessibilityLabel("肉鱼桌宠控制中心")

        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        background.state = .active
        panel.contentView = background

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -24),
            content.topAnchor.constraint(equalTo: background.topAnchor, constant: 30),
            content.bottomAnchor.constraint(lessThanOrEqualTo: background.bottomAnchor, constant: -20)
        ])

        content.addArrangedSubview(makeHeader())
        content.addArrangedSubview(makeSceneCard())

        pageControl.segmentStyle = .rounded
        pageControl.selectedSegment = 0
        pageControl.target = self
        pageControl.action = #selector(pageChanged(_:))
        pageControl.translatesAutoresizingMaskIntoConstraints = false
        pageControl.widthAnchor.constraint(equalToConstant: 408).isActive = true
        pageControl.heightAnchor.constraint(equalToConstant: 32).isActive = true
        pageControl.setAccessibilityLabel("控制中心页面")
        content.addArrangedSubview(pageControl)

        pageHost.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pageHost.widthAnchor.constraint(equalToConstant: 408),
            pageHost.heightAnchor.constraint(equalToConstant: 300)
        ])
        companionPage = makeCompanionPage()
        settingsPage = makeSettingsPage()
        if let companionPage, let settingsPage {
            pageHost.addSubview(companionPage)
            pageHost.addSubview(settingsPage)
            for page in [companionPage, settingsPage] {
                page.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    page.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
                    page.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
                    page.topAnchor.constraint(equalTo: pageHost.topAnchor),
                    page.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor)
                ])
            }
        }
        content.addArrangedSubview(pageHost)
        content.addArrangedSubview(makePrivacyFooter())
        updateVisiblePage()
        // Choosing the first control keeps AppKit from connecting the others by itself.
        panel.recalculateKeyViewLoop()
        panel.initialFirstResponder = pageControl

        return panel
    }

    private func makeHeader() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setAccessibilityLabel("肉鱼桌宠图标")
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 54),
            icon.heightAnchor.constraint(equalToConstant: 54)
        ])

        let title = NSTextField(labelWithString: "肉鱼桌宠")
        title.font = NSFont.systemFont(ofSize: 24, weight: .bold)
        let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "开发版"
        let subtitle = NSTextField(
            labelWithString: "Ambient Companion · v\(version) · 会在桌面长大"
        )
        subtitle.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        subtitle.textColor = .quietText

        let labels = NSStackView(views: [title, subtitle])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3

        let header = NSStackView(views: [icon, labels])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 13
        header.translatesAutoresizingMaskIntoConstraints = false
        header.widthAnchor.constraint(equalToConstant: 408).isActive = true
        return header
    }

    private func makeSceneCard() -> NSView {
        sceneCard.setAccessibilityElement(true)
        sceneCard.setAccessibilityRole(.group)
        NSLayoutConstraint.activate([
            sceneCard.widthAnchor.constraint(equalToConstant: 408),
            sceneCard.heightAnchor.constraint(equalToConstant: 94)
        ])

        sceneIconLabel.font = NSFont.systemFont(ofSize: 32)
        sceneIconLabel.alignment = .center
        sceneIconLabel.translatesAutoresizingMaskIntoConstraints = false
        sceneIconLabel.setAccessibilityElement(false)

        sceneTitleLabel.font = NSFont.systemFont(ofSize: 19, weight: .bold)
        sceneDetailLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        sceneDetailLabel.textColor = .quietText
        sceneDetailLabel.lineBreakMode = .byTruncatingMiddle
        sceneDetailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let labels = NSStackView(views: [sceneTitleLabel, sceneDetailLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 4
        labels.translatesAutoresizingMaskIntoConstraints = false

        statusPillLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        statusPillLabel.textColor = .white
        statusPillLabel.setAccessibilityLabel("感知状态")
        statusPill.hold(statusPillLabel, minimumWidth: 58, height: 24)

        sceneCard.addSubview(sceneIconLabel)
        sceneCard.addSubview(labels)
        sceneCard.addSubview(statusPill)
        NSLayoutConstraint.activate([
            sceneIconLabel.leadingAnchor.constraint(equalTo: sceneCard.leadingAnchor, constant: 18),
            sceneIconLabel.centerYAnchor.constraint(equalTo: sceneCard.centerYAnchor),
            sceneIconLabel.widthAnchor.constraint(equalToConstant: 48),
            labels.leadingAnchor.constraint(equalTo: sceneIconLabel.trailingAnchor, constant: 14),
            labels.centerYAnchor.constraint(equalTo: sceneCard.centerYAnchor),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: statusPill.leadingAnchor, constant: -10),
            statusPill.trailingAnchor.constraint(equalTo: sceneCard.trailingAnchor, constant: -16),
            statusPill.centerYAnchor.constraint(equalTo: sceneCard.centerYAnchor)
        ])
        return sceneCard
    }

    private func makeCompanionPage() -> NSView {
        let page = NSView()

        companionCard.setAccessibilityElement(true)
        companionCard.setAccessibilityRole(.group)
        companionCard.setAccessibilityLabel("陪伴进度")

        levelTitleLabel.font = NSFont.systemFont(ofSize: 18, weight: .bold)
        levelTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        experienceLabel.font = NSFont.monospacedDigitSystemFont(
            ofSize: 11,
            weight: .medium
        )
        experienceLabel.textColor = .quietText
        experienceLabel.translatesAutoresizingMaskIntoConstraints = false

        streakLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        streakPill.hold(streakLabel, minimumWidth: 86, height: 22)

        progressBar.translatesAutoresizingMaskIntoConstraints = false

        careLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        careLabel.textColor = .companionText
        careLabel.lineBreakMode = .byClipping
        careLabel.translatesAutoresizingMaskIntoConstraints = false

        companionCard.addSubview(levelTitleLabel)
        companionCard.addSubview(experienceLabel)
        companionCard.addSubview(streakPill)
        companionCard.addSubview(progressBar)
        companionCard.addSubview(careLabel)
        NSLayoutConstraint.activate([
            companionCard.heightAnchor.constraint(equalToConstant: 108),
            levelTitleLabel.leadingAnchor.constraint(equalTo: companionCard.leadingAnchor, constant: 16),
            levelTitleLabel.topAnchor.constraint(equalTo: companionCard.topAnchor, constant: 14),
            streakPill.trailingAnchor.constraint(equalTo: companionCard.trailingAnchor, constant: -14),
            streakPill.centerYAnchor.constraint(equalTo: levelTitleLabel.centerYAnchor),
            experienceLabel.leadingAnchor.constraint(equalTo: levelTitleLabel.leadingAnchor),
            experienceLabel.topAnchor.constraint(equalTo: levelTitleLabel.bottomAnchor, constant: 3),
            progressBar.leadingAnchor.constraint(equalTo: companionCard.leadingAnchor, constant: 16),
            progressBar.trailingAnchor.constraint(equalTo: companionCard.trailingAnchor, constant: -16),
            progressBar.topAnchor.constraint(equalTo: experienceLabel.bottomAnchor, constant: 8),
            progressBar.heightAnchor.constraint(equalToConstant: 7),
            careLabel.leadingAnchor.constraint(equalTo: progressBar.leadingAnchor),
            careLabel.trailingAnchor.constraint(equalTo: progressBar.trailingAnchor),
            careLabel.topAnchor.constraint(equalTo: progressBar.bottomAnchor, constant: 8)
        ])

        let actionGrid = NSGridView(views: [
            [
                makeCompanionButton("🫳 摸摸", action: #selector(patPressed)),
                makeCompanionButton("🍪 喂食", action: #selector(feedPressed))
            ],
            [
                makeCompanionButton("✨ 夸夸", action: #selector(praisePressed)),
                makeCompanionButton("🔮 今日签", action: #selector(fortunePressed))
            ],
            [
                makeCompanionButton("🐾 散步", action: #selector(walkPressed)),
                makeCompanionButton("🎉 庆祝", action: #selector(celebratePressed))
            ]
        ])
        actionGrid.rowSpacing = 8
        actionGrid.columnSpacing = 10
        actionGrid.translatesAutoresizingMaskIntoConstraints = false
        for row in 0..<3 {
            actionGrid.row(at: row).height = 44
        }
        for column in 0..<2 {
            actionGrid.column(at: column).width = 199
        }

        companionHintLabel.font = NSFont.systemFont(ofSize: 11)
        companionHintLabel.textColor = .quietText
        companionHintLabel.alignment = .center
        companionHintLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [companionCard, actionGrid, companionHintLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            stack.topAnchor.constraint(equalTo: page.topAnchor),
            companionCard.widthAnchor.constraint(equalToConstant: 408),
            actionGrid.widthAnchor.constraint(equalToConstant: 408),
            companionHintLabel.widthAnchor.constraint(equalToConstant: 408)
        ])
        return page
    }

    private func makeCompanionButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        button.toolTip = "立即与肉鱼互动"
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 199),
            button.heightAnchor.constraint(equalToConstant: 44)
        ])
        button.setAccessibilityLabel(title.replacingOccurrences(
            of: #"^[^\s]+\s"#,
            with: "",
            options: .regularExpression
        ))
        return button
    }

    private func makeSettingsPage() -> NSView {
        let page = NSView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 11
        stack.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            stack.topAnchor.constraint(equalTo: page.topAnchor)
        ])

        stack.addArrangedSubview(makeSectionTitle(
            "感知方式",
            subtitle: "按需开启，所有识别只在你的 Mac 上完成"
        ))
        stack.addArrangedSubview(makeAwarenessControls())
        stack.addArrangedSubview(makeSectionTitle(
            "桌宠大小",
            subtitle: "也可按住 Option 滚动微调"
        ))
        configureSegmentedControl(scaleControl, label: "桌宠大小", action: #selector(scaleChanged(_:)))
        stack.addArrangedSubview(scaleControl)
        stack.addArrangedSubview(makeSectionTitle(
            "OCR 节奏",
            subtitle: "越慢越省电，仅在 OCR 开启后生效"
        ))
        configureSegmentedControl(intervalControl, label: "OCR 节奏", action: #selector(intervalChanged(_:)))
        stack.addArrangedSubview(intervalControl)
        stack.addArrangedSubview(makeActionRow())
        return page
    }

    private func makeSectionTitle(_ title: String, subtitle: String) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let subtitleLabel = NSTextField(labelWithString: subtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 11)
        subtitleLabel.textColor = .quietText
        let stack = NSStackView(views: [titleLabel, subtitleLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        return stack
    }

    private func makeAwarenessControls() -> NSView {
        awarenessToggle.target = self
        awarenessToggle.action = #selector(awarenessChanged(_:))
        awarenessToggle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        awarenessToggle.toolTip = "根据前台 App 和可选本地 OCR 自动切换状态"

        ocrToggle.target = self
        ocrToggle.action = #selector(ocrChanged(_:))
        ocrToggle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        ocrToggle.toolTip = "只识别当前前台窗口，不保存画面或文字"

        let toggles = NSStackView(views: [awarenessToggle, ocrToggle])
        toggles.orientation = .horizontal
        toggles.alignment = .centerY
        toggles.distribution = .fillEqually

        permissionLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let stack = NSStackView(views: [toggles, permissionLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: 408).isActive = true
        return stack
    }

    private func configureSegmentedControl(
        _ control: NSSegmentedControl,
        label: String,
        action: Selector
    ) {
        control.setAccessibilityLabel(label)
        control.segmentStyle = .rounded
        control.target = self
        control.action = action
        control.translatesAutoresizingMaskIntoConstraints = false
        control.widthAnchor.constraint(equalToConstant: 408).isActive = true
        control.heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    private func makeActionRow() -> NSView {
        refreshButton.title = "立即识别"
        refreshButton.target = self
        refreshButton.action = #selector(refreshPressed)
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "立即重新判断当前场景"

        let bringBack = NSButton(
            title: "叫她回来",
            target: self,
            action: #selector(bringBackPressed)
        )
        bringBack.bezelStyle = .rounded
        bringBack.toolTip = "把桌宠移回当前可见屏幕"

        let privacy = NSButton(
            title: "隐私说明",
            target: self,
            action: #selector(privacyPressed)
        )
        privacy.bezelStyle = .rounded
        privacy.toolTip = "查看权限用途与本地处理方式"

        let stack = NSStackView(views: [refreshButton, bringBack, privacy])
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: 408).isActive = true
        stack.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return stack
    }

    private func makePrivacyFooter() -> NSView {
        let footer = NSTextField(
            labelWithString: "● 100% 本地运行    无遥测    不上传屏幕内容"
        )
        footer.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        footer.textColor = NSColor.labelColor
        footer.alignment = .center
        footer.toolTip = "场景识别和陪伴进度都只保存在这台 Mac"
        footer.setAccessibilityLabel(
            "百分之百本地运行，无遥测，不上传屏幕内容"
        )
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.widthAnchor.constraint(equalToConstant: 408).isActive = true
        return footer
    }

    private func updateCompanion(_ companion: CompanionSnapshot) {
        levelTitleLabel.stringValue = "Lv.\(companion.level) · \(companion.levelTitle)"
        if let needed = companion.experienceForNextLevel {
            experienceLabel.stringValue =
                "陪伴值 \(companion.experienceInLevel) / \(needed)"
        } else {
            experienceLabel.stringValue =
                "陪伴值 \(companion.totalExperience) · 已满级"
        }
        progressBar.progress = companion.levelProgress
        streakLabel.stringValue = companion.streak > 0
            ? "🔥 连续 \(companion.streak) 天"
            : "🌱 今天开始"

        careLabel.stringValue = CompanionCareItem.allCases.map { item in
            let marker = companion.completedCareItems.contains(item) ? "✓" : "○"
            return "\(marker) \(item.title)"
        }.joined(separator: "   ")
        careLabel.setAccessibilityLabel(
            "今日照顾完成 \(companion.completedCareCount) 项，共 \(companion.careGoal) 项"
        )
        companionCard.setAccessibilityValue(
            "等级 \(companion.level)，\(companion.levelTitle)，"
                + "今日照顾 \(companion.completedCareCount) / \(companion.careGoal)，"
                + "连续 \(companion.streak) 天"
        )
        companionHintLabel.stringValue = companion.isDailyCareComplete
            ? "今日照顾完成！明天再来，连续天数会继续增加。"
            : "每天完成四件小事，连续照顾会点亮火苗。"
    }

    private func nearestIntervalSegment(_ interval: TimeInterval) -> Int {
        let values: [TimeInterval] = [8, 15, 30]
        return values.indices.min(by: {
            abs(values[$0] - interval) < abs(values[$1] - interval)
        }) ?? 1
    }

    private func updateVisiblePage() {
        let showsCompanion = pageControl.selectedSegment != 1
        companionPage?.isHidden = !showsCompanion
        settingsPage?.isHidden = showsCompanion
    }

    @objc private func pageChanged(_ sender: NSSegmentedControl) {
        updateVisiblePage()
    }

    @objc private func awarenessChanged(_ sender: NSButton) {
        onAwarenessChanged?(sender.state == .on)
    }

    @objc private func ocrChanged(_ sender: NSButton) {
        onOCRChanged?(sender.state == .on)
    }

    @objc private func scaleChanged(_ sender: NSSegmentedControl) {
        guard PetSize.allCases.indices.contains(sender.selectedSegment) else { return }
        onScaleChanged?(PetSize.allCases[sender.selectedSegment].scale)
    }

    @objc private func intervalChanged(_ sender: NSSegmentedControl) {
        let values: [TimeInterval] = [8, 15, 30]
        guard values.indices.contains(sender.selectedSegment) else { return }
        onIntervalChanged?(values[sender.selectedSegment])
    }

    @objc private func refreshPressed() {
        onRefresh?()
    }

    @objc private func bringBackPressed() {
        onBringBack?()
    }

    @objc private func privacyPressed() {
        onPrivacy?()
    }

    @objc private func patPressed() {
        onPat?()
    }

    @objc private func feedPressed() {
        onFeed?()
    }

    @objc private func praisePressed() {
        onPraise?()
    }

    @objc private func fortunePressed() {
        onFortune?()
    }

    @objc private func walkPressed() {
        onWalk?()
    }

    @objc private func celebratePressed() {
        onCelebrate?()
    }
}
