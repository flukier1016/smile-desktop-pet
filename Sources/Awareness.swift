import AppKit
import CoreGraphics

enum PetMotion {
    case calm
    case focus
    case busy
    case panic
    case dance
    case sleepy
    case celebrate
}

enum PetScene: String, CaseIterable {
    case companion
    case coding
    case debugging
    case success
    case spreadsheet
    case finance
    case jailWork
    case writing
    case reading
    case research
    case presentation
    case meeting
    case messaging
    case email
    case design
    case browsing
    case entertainment
    case music
    case gaming
    case shopping
    case breakTime
    case away
    case lateNight

    var title: String {
        switch self {
        case .companion: return "陪伴待机"
        case .coding: return "认真写代码"
        case .debugging: return "报错抢救中"
        case .success: return "胜利撒花"
        case .spreadsheet: return "表格苦工"
        case .finance: return "盯盘模式"
        case .jailWork: return "工位服刑"
        case .writing: return "奋笔疾书"
        case .reading: return "安静读书"
        case .research: return "资料侦探"
        case .presentation: return "汇报冲刺"
        case .meeting: return "开会静音"
        case .messaging: return "消息轰炸"
        case .email: return "邮件清零"
        case .design: return "灵感施工"
        case .browsing: return "网上冲浪"
        case .entertainment: return "快乐摸鱼"
        case .music: return "跟着摇摆"
        case .gaming: return "游戏助威"
        case .shopping: return "购物冷静期"
        case .breakTime: return "合法休息"
        case .away: return "等你回来"
        case .lateNight: return "深夜劝退"
        }
    }

    var emoji: String {
        switch self {
        case .companion: return "🌸"
        case .coding: return "💻"
        case .debugging: return "🚨"
        case .success: return "🎉"
        case .spreadsheet: return "📊"
        case .finance: return "📈"
        case .jailWork: return "⛓️"
        case .writing: return "✍️"
        case .reading: return "📖"
        case .research: return "🔎"
        case .presentation: return "🖥️"
        case .meeting: return "🎙️"
        case .messaging: return "💬"
        case .email: return "📨"
        case .design: return "🎨"
        case .browsing: return "🌐"
        case .entertainment: return "🍿"
        case .music: return "🎵"
        case .gaming: return "🎮"
        case .shopping: return "🛒"
        case .breakTime: return "☕"
        case .away: return "💤"
        case .lateNight: return "🌙"
        }
    }

    var accentColor: NSColor {
        switch self {
        case .debugging: return NSColor(calibratedRed: 0.93, green: 0.25, blue: 0.25, alpha: 1)
        case .success: return NSColor(calibratedRed: 0.16, green: 0.72, blue: 0.42, alpha: 1)
        case .coding: return NSColor(calibratedRed: 0.35, green: 0.53, blue: 0.95, alpha: 1)
        case .spreadsheet, .finance: return NSColor(calibratedRed: 0.12, green: 0.66, blue: 0.45, alpha: 1)
        case .jailWork: return NSColor(calibratedWhite: 0.31, alpha: 1)
        case .writing, .reading, .research: return NSColor(calibratedRed: 0.70, green: 0.47, blue: 0.24, alpha: 1)
        case .presentation, .meeting: return NSColor(calibratedRed: 0.55, green: 0.35, blue: 0.88, alpha: 1)
        case .messaging, .email: return NSColor(calibratedRed: 0.19, green: 0.62, blue: 0.88, alpha: 1)
        case .design: return NSColor(calibratedRed: 0.94, green: 0.36, blue: 0.63, alpha: 1)
        case .entertainment, .music, .gaming: return NSColor(calibratedRed: 0.95, green: 0.42, blue: 0.32, alpha: 1)
        case .shopping: return NSColor(calibratedRed: 0.93, green: 0.36, blue: 0.50, alpha: 1)
        case .away, .lateNight: return NSColor(calibratedRed: 0.31, green: 0.38, blue: 0.58, alpha: 1)
        case .companion, .browsing, .breakTime: return NSColor(calibratedRed: 0.90, green: 0.31, blue: 0.35, alpha: 1)
        }
    }

    var ambientSymbols: [String] {
        switch self {
        case .companion: return ["♥︎", "✦"]
        case .coding: return ["⌘", "{ }", "</>"]
        case .debugging: return ["!", "×", "⚠︎"]
        case .success: return ["✓", "★", "✦"]
        case .spreadsheet: return ["Σ", "%", "▦"]
        case .finance: return ["↗", "$", "¥"]
        case .jailWork: return ["...", "DDL", "⏱"]
        case .writing: return ["✎", "A", "…"]
        case .reading: return ["📚", "「」", "…"]
        case .research: return ["?", "⌕", "✦"]
        case .presentation: return ["▶", "◆", "01"]
        case .meeting: return ["🔇", "…", "✓"]
        case .messaging: return ["●", "99+", "…"]
        case .email: return ["@", "↩", "✓"]
        case .design: return ["◇", "✦", "◯"]
        case .browsing: return ["⌁", "www", "↗"]
        case .entertainment: return ["▶", "🍿", "✦"]
        case .music: return ["♪", "♫", "♬"]
        case .gaming: return ["+1", "★", "⚡"]
        case .shopping: return ["¥", "%", "♡"]
        case .breakTime: return ["☕", "～", "✦"]
        case .away: return ["z", "Z", "…"]
        case .lateNight: return ["☾", "z", "✦"]
        }
    }

    var motion: PetMotion {
        switch self {
        case .coding, .spreadsheet, .finance, .writing, .reading, .research, .presentation:
            return .focus
        case .debugging:
            return .panic
        case .success:
            return .celebrate
        case .jailWork, .email:
            return .busy
        case .entertainment, .music, .gaming:
            return .dance
        case .away, .lateNight:
            return .sleepy
        default:
            return .calm
        }
    }

    var arrivalPhrases: [String] {
        switch self {
        case .companion: return ["我陪着你，慢慢来～", "桌面巡逻员已就位！"]
        case .coding: return ["代码护法上线，今天也要一次跑通！", "我盯着括号，你放心写。"]
        case .debugging: return ["别慌！报错只是代码在撒娇。", "红字出现，抢救小队集合！"]
        case .success: return ["通过啦！这不得撒个花？", "胜利！快乐加载到 100%！"]
        case .spreadsheet: return ["表格打开，灵魂自动网格化。", "这一格填完，还有下一格。"]
        case .finance: return ["盯盘开始，先稳住心跳。", "K 线可以动，纪律不能动。"]
        case .jailWork: return ["欢迎来到工位服刑现场。", "今日刑期：直到文件保存成功。"]
        case .writing: return ["灵感开机，先写出来再说。", "空白页别怕，我陪你填满。"]
        case .reading: return ["嘘，书虫模式启动。", "翻一页，脑袋升级一点点。"]
        case .research: return ["资料侦探出动，线索别想跑。", "让我看看这条引用靠不靠谱。"]
        case .presentation: return ["汇报模式！字少一点，重点大一点。", "下一页一定是全场最佳。"]
        case .meeting: return ["开会啦，我先替你静音。", "表情管理已上线，灵魂稍后回来。", "我替你守着桌面，记得留行动项。"]
        case .messaging: return ["消息好多，我帮你守住红点！", "先回最重要的，其他慢慢来。"]
        case .email: return ["收件箱清零行动开始。", "一封一封回，不和红点硬刚。"]
        case .design: return ["灵感施工中，闲人请绕行。", "这个颜色，有点东西！"]
        case .browsing: return ["网上冲浪，记得别漂太远。", "我只是查资料，真的。"]
        case .entertainment: return ["摸鱼雷达已锁定！", "这段看完就工作，对吧？"]
        case .music: return ["节拍来了，肩膀借我摇一下！", "今日桌面演唱会正式开场。"]
        case .gaming: return ["我负责加油，你负责别上头！", "胜负先放一边，操作要帅。"]
        case .shopping: return ["先加入购物车，冷静十分钟。", "买前问三遍：真的需要吗？"]
        case .breakTime: return ["合法休息开始，谁都不许催。", "喝口水，眼睛也放个假。"]
        case .away: return ["你先忙，我在这里打个盹。", "离开检测到，替你守桌面。"]
        case .lateNight: return ["这么晚还在忙？下班警报！", "月亮都打卡了，你怎么还没走？"]
        }
    }

    var idlePhrases: [String] {
        switch self {
        case .coding: return ["先跑测试，再宣布胜利。", "这行看起来很可疑，我盯住它了。", "保存了吗？我只是提醒一下。", "我不催你。这个 bug 我们一起盯。"]
        case .debugging: return ["从第一条报错开始看，别被红色吓到。", "复现、定位、修掉，三步走！"]
        case .success: return ["测试绿了，今天你就是版本之神。", "这个提交值得一块小蛋糕！"]
        case .spreadsheet: return ["合并单元格，职场危险动作。", "公式别拖错列，我看着呢。"]
        case .finance: return ["不追涨，不上头，先看风险。", "数字会说话，日期也要一起看。", "先看风险，再看机会。别追那根线。"]
        case .jailWork: return ["工位无期，咖啡缓刑。", "再坚持五分钟，然后真的休息。"]
        case .writing: return ["先完成，再完美。", "删掉一句废话，文章轻了一点。"]
        case .reading: return ["看到重点记一下，未来的你会感谢。", "读累了就眺望二十秒。"]
        case .research: return ["来源、日期、口径，一个都不能少。", "二手转述先放旁边，找原文！"]
        case .presentation: return ["一页只讲一个重点。", "字号再大点，后排也想活。"]
        case .meeting: return ["这段能不能变成一句行动项？", "会议纪要：谁、做什么、什么时候。"]
        case .messaging: return ["红点不是 KPI，先做重要的。", "能一句说清，就别发九段语音。"]
        case .email: return ["能归档的别让它继续住在收件箱。", "标题写清楚，未来少找十分钟。"]
        case .design: return ["对齐一下，世界和平。", "留白不是空，是呼吸。"]
        case .browsing: return ["第几个标签页了？", "查完这条就回来，我记住了。"]
        case .entertainment: return ["下一集按钮很危险。", "摸鱼可以，记得浮上来呼吸。", "五分钟可以。第六分钟我会眨眼。"]
        case .music: return ["这首可以！桌面舞池继续。", "音量别太大，耳朵也要下班。"]
        case .gaming: return ["输了不气，赢了不飘。", "坐直一点，下一把更稳。"]
        case .shopping: return ["收藏不等于购买，钱包松了口气。", "先比价，再看退货规则。"]
        case .breakTime: return ["休息不是偷懒，是续航。", "肩膀放松，深呼吸一下。"]
        case .away: return ["Zzz…桌面一切正常。", "我替你守着，放心去吧。"]
        case .lateNight: return ["保存、提交、关电脑，一气呵成。", "明天的脑子会比现在好用。"]
        case .companion: return ["你工作，我负责可爱。", "喝水了吗？我看着你呢。"]
        }
    }

    static let workScenes: [PetScene] = [
        .coding, .debugging, .success, .spreadsheet, .finance,
        .jailWork, .writing, .research, .presentation
    ]

    static let communicationScenes: [PetScene] = [
        .meeting, .messaging, .email, .design, .reading
    ]

    static let lifeScenes: [PetScene] = [
        .browsing, .entertainment, .music, .gaming, .shopping,
        .breakTime, .away, .lateNight, .companion
    ]
}

/// The menu keeps the last one, even during a pause. So it holds no text of a window.
struct AwarenessSnapshot {
    let appName: String
    let bundleIdentifier: String
    /// What the window contributed, or nil if only the app was looked at.
    let evidence: WindowEvidence?
    let idleSeconds: TimeInterval
    let activeDuration: TimeInterval
    let capturedAt: Date

    var sourceLabel: String {
        switch evidence {
        case nil: return "前台 App"
        case .title: return "前台 App＋窗口标题"
        case .addressBar, .text: return "前台 App＋本地 OCR"
        }
    }
}

// Invalidating a request makes its result unusable, but preserves the in-flight
// slot until completion so rapid app switches cannot queue overlapping captures.
struct OCRScanState {
    struct Request: Equatable {
        let id = UUID()
        let generation: UInt64
        let startedAt: Date
    }
    /// A capture that never reports back must not end recognition for good.
    static let patience: TimeInterval = 60

    private(set) var inFlight: Request?
    private var generation: UInt64 = 0

    mutating func begin(at date: Date) -> Request? {
        if let inFlight, (0..<Self.patience).contains(date.timeIntervalSince(inFlight.startedAt)) { return nil }
        let request = Request(generation: generation, startedAt: date)
        inFlight = request
        return request
    }

    mutating func invalidate() { generation &+= 1 }

    mutating func complete(_ request: Request) -> Bool {
        guard inFlight == request else { return false }
        inFlight = nil
        return request.generation == generation
    }
}

/// The three facts about the frontmost app that awareness is allowed to know.
struct ForegroundApp: Equatable {
    let name: String
    let bundleIdentifier: String
    let processIdentifier: pid_t

    init(name: String, bundleIdentifier: String, processIdentifier: pid_t) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.processIdentifier = processIdentifier
    }

    init(_ application: NSRunningApplication) {
        self.init(
            name: application.localizedName ?? "",
            bundleIdentifier: application.bundleIdentifier ?? "",
            processIdentifier: application.processIdentifier
        )
    }
}

final class AwarenessEngine {
    typealias Reader = (WindowEvidence, pid_t, @escaping (WindowReading) -> Void) -> Void

    private let permissionCheck: () -> Bool
    private let permissionRequest: () -> Bool
    private let applicationProvider: () -> ForegroundApp?
    private let idleTimeProvider: () -> TimeInterval
    private let isLowPower: () -> Bool
    private let reader: Reader
    private let now: () -> Date
    private let defaults: UserDefaults
    private(set) var timer: Timer?
    private var appChangeWork: DispatchWorkItem?
    private var applicationObserver: NSObjectProtocol?
    private var scanState = OCRScanState()
    private var isRunning = false
    private var isSuspended = false
    private var reading = WindowReading()
    private var lastReadingDate = Date.distantPast
    private var lastReadingTook: TimeInterval = 0
    private var lastExternalApplication: ForegroundApp?
    private var lastApplication: ForegroundApp?
    private var lastDeliveredBundleIdentifier = ""
    private var workStarted: Date
    private var lastWorkDate = Date.distantPast
    private var lastScene: PetScene = .companion
    private var lastSceneChange = Date.distantPast
    private var callIsInFront = false
    private var callApplication: String?
    private var lastCallDate: Date?
    private var manualScene: PetScene?
    private var pausedUntil: Date?

    var onSceneChange: ((PetScene) -> Void)?
    var onSnapshot: ((AwarenessSnapshot) -> Void)?

    init(
        defaults: UserDefaults = .standard,
        applicationProvider: @escaping () -> ForegroundApp? = {
            NSWorkspace.shared.frontmostApplication.map(ForegroundApp.init)
        },
        permissionCheck: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
        permissionRequest: @escaping () -> Bool = { CGRequestScreenCaptureAccess() },
        idleTimeProvider: @escaping () -> TimeInterval = { AwarenessEngine.inputIdleSeconds() },
        isLowPower: @escaping () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled },
        reader: @escaping Reader = { WindowReader.read($0, of: $1, completion: $2) },
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.applicationProvider = applicationProvider
        self.permissionCheck = permissionCheck
        self.permissionRequest = permissionRequest
        self.idleTimeProvider = idleTimeProvider
        self.isLowPower = isLowPower
        self.reader = reader
        self.now = now
        workStarted = now()
    }

    deinit {
        timer?.invalidate()
        appChangeWork?.cancel()
        if let applicationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(applicationObserver)
        }
    }

    var isEnabled: Bool {
        defaults.object(forKey: "awarenessEnabled") == nil || defaults.bool(forKey: "awarenessEnabled")
    }
    var isOCREnabled: Bool { defaults.bool(forKey: "screenOCREnabled") }
    var ocrInterval: TimeInterval {
        let saved = defaults.double(forKey: "ocrInterval")
        return saved.isFinite && saved >= 5 ? min(saved, 300) : 15
    }
    /// Asked anew each time, because it can change while nothing is being read.
    var hasScreenCapturePermission: Bool { isOCREnabled && permissionCheck() }
    var isPaused: Bool { pausedUntil.map { $0 > now() } ?? false }
    /// A call goes on behind the slides the person shares, so it counts for half an
    /// hour after its app was last in front.
    var isInCall: Bool { lastCallDate.map { (0..<1800).contains(now().timeIntervalSince($0)) } ?? false }
    var selectedManualScene: PetScene? { manualScene }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        applicationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.isEnabled, !self.isSuspended,
                  !self.isPaused, self.manualScene == nil else { return }
            self.appChangeWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refreshNow() }
            self.appChangeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        refreshNow()
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        appChangeWork?.cancel()
        appChangeWork = nil
        if let applicationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(applicationObserver)
            self.applicationObserver = nil
        }
        forgetReading()
    }

    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        forgetReading()
        refreshNow()
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "awarenessEnabled")
        forgetReading()
        pausedUntil = nil
        manualScene = nil
        lastScene = .companion
        lastSceneChange = .distantPast
        (callIsInFront, lastCallDate) = (false, nil)
        refreshNow()
    }

    func setOCREnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "screenOCREnabled")
        forgetReading()
        refreshNow()
    }

    func setOCRInterval(_ interval: TimeInterval) {
        defaults.set(interval.isFinite ? max(5, min(300, interval)) : 15, forKey: "ocrInterval")
        readNow()
    }

    func pause(for duration: TimeInterval) {
        pausedUntil = now().addingTimeInterval(duration)
        forgetReading()
        refreshNow()
    }

    func resumeAutomatic() {
        pausedUntil = nil
        manualScene = nil
        // A previewed "报错" or "胜利" must not be held like a detected one.
        lastSceneChange = .distantPast
        forgetReading()
        refreshNow()
    }

    /// A preview says nothing about the screen, so nothing is looked at for it.
    func preview(_ scene: PetScene) {
        manualScene = scene
        pausedUntil = nil
        forgetReading()
        timer?.invalidate()
        timer = nil
        lastScene = scene
        lastSceneChange = now()
        onSceneChange?(scene)
    }

    func requestScreenCapturePermission() -> Bool { permissionCheck() || permissionRequest() }

    /// "立即识别一次" also reads the window again, however recent the last reading is.
    func readNow() {
        lastReadingDate = .distantPast
        refreshNow()
    }

    func refreshNow() {
        timer?.invalidate()
        timer = nil
        guard isRunning, isEnabled, !isSuspended else { return }
        if let pausedUntil, pausedUntil > now() {
            scheduleRefresh(after: pausedUntil.timeIntervalSince(now()))
            return
        }
        pausedUntil = nil
        guard manualScene == nil else { return }
        let nextReading = scan()
        scheduleRefresh(after: min(isLowPower() ? 30 : 15, max(1, nextReading ?? .infinity)))
    }

    private func scheduleRefresh(after interval: TimeInterval) {
        let delay = max(0.1, interval)
        timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.refreshNow() }
        timer?.tolerance = min(1, delay * 0.1)
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    /// Drops what the last window said and lets the next one be read at once, unless
    /// that would break the promise to look only every 30 seconds in Low Power Mode.
    private func forgetReading() {
        scanState.invalidate()
        reading = WindowReading()
        if !isLowPower() { lastReadingDate = .distantPast }
    }

    /// Looks at the app, and at its window where that can add something. Returns the
    /// seconds until the window is due again, or nil if there is nothing to wait for.
    private func scan() -> TimeInterval? {
        let application = externalFrontmostApplication()
        let idle = idleTimeProvider()
        let profile = AwarenessClassifier.profile(
            appName: application?.name ?? "", bundleIdentifier: application?.bundleIdentifier ?? ""
        )
        trackWork(isWork: profile.isWork, idle: idle)
        if application != lastApplication {
            lastApplication = application
            forgetReading()
        }
        let mayRead = hasScreenCapturePermission
        if !mayRead { forgetReading() }

        // The app alone gives an answer. A slow reading never holds it up.
        let scene = deliverScene(for: application, evidence: reading.isEmpty ? nil : profile.evidence, idle: idle)
        if scene == .away { forgetReading() }
        guard mayRead, idle < AwarenessClassifier.idleLimit,
              let application, let evidence = profile.evidence else { return nil }

        // An old or busy Mac looks less often instead of working harder.
        let interval = max(isLowPower() ? 30 : 0, ocrInterval, 10 * lastReadingTook)
        let elapsed = now().timeIntervalSince(lastReadingDate)
        // A clock that was set back must not postpone the next reading.
        if (0..<interval).contains(elapsed) { return interval - elapsed }
        guard let request = scanState.begin(at: now()) else { return nil }
        lastReadingDate = now()
        reader(evidence, application.processIdentifier) { [weak self] result in
            DispatchQueue.main.async { self?.finish(request, with: result, from: application) }
        }
        return nil
    }

    private func finish(_ request: OCRScanState.Request, with result: WindowReading, from application: ForegroundApp) {
        // A lost capture that turns up after all says nothing about the speed of the Mac.
        if scanState.inFlight == request { lastReadingTook = max(0, min(30, now().timeIntervalSince(request.startedAt))) }
        if scanState.complete(request), isRunning, isEnabled, !isSuspended, !isPaused,
           manualScene == nil, externalFrontmostApplication() == application, hasScreenCapturePermission {
            reading = result
        }
        refreshNow()
    }

    private func deliverScene(
        for application: ForegroundApp?, evidence: WindowEvidence?, idle: TimeInterval
    ) -> PetScene {
        let date = now()
        let snapshot = AwarenessSnapshot(
            appName: application?.name ?? "桌面", bundleIdentifier: application?.bundleIdentifier ?? "",
            evidence: evidence,
            idleSeconds: idle, activeDuration: date.timeIntervalSince(workStarted), capturedAt: date
        )
        func classify(idle: TimeInterval) -> PetScene {
            AwarenessClassifier.classify(
                appName: snapshot.appName, bundleIdentifier: snapshot.bundleIdentifier,
                windowTitle: reading.title, ocrText: reading.text,
                idleSeconds: idle, activeDuration: snapshot.activeDuration,
                hour: Calendar.current.component(.hour, from: date)
            )
        }
        let scene = classify(idle: idle)
        onSnapshot?(snapshot)

        let appChanged = snapshot.bundleIdentifier != lastDeliveredBundleIdentifier
        lastDeliveredBundleIdentifier = snapshot.bundleIdentifier
        let isHeld = !appChanged && [.debugging, .success].contains(lastScene)
            && (0..<16).contains(date.timeIntervalSince(lastSceneChange))
        if scene != lastScene, !isHeld {
            lastScene = scene
            lastSceneChange = date
            onSceneChange?(scene)
        }
        // Only now, so that the start of a call is still greeted. Whoever just listens for a
        // long time counts as away, but has not left the call until another app is in front.
        if scene != .away { callIsInFront = scene == .meeting }
        if scene == .meeting { callApplication = snapshot.bundleIdentifier }
        if scene == .away, appChanged {
            // Nobody reads the address of a call in a browser now, so its app has to do.
            callIsInFront = classify(idle: 0) == .meeting || isInCall && snapshot.bundleIdentifier == callApplication
        }
        if callIsInFront { lastCallDate = date }
        return scene
    }

    /// Opening the control center must not make the pet watch itself.
    private func externalFrontmostApplication() -> ForegroundApp? {
        let current = applicationProvider()
        if current?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApplication = current
        }
        return lastExternalApplication ?? current
    }

    /// Work is one stretch across editors, terminals, sheets, and documents. A glance
    /// at a message does not end it. Five minutes elsewhere, without input, or asleep do.
    private func trackWork(isWork: Bool, idle: TimeInterval) {
        let date = now(), limit = AwarenessClassifier.idleLimit
        if idle >= limit || !(0..<limit).contains(date.timeIntervalSince(lastWorkDate)) { workStarted = date }
        if isWork { lastWorkDate = date }
    }

    static func inputIdleSeconds() -> TimeInterval {
        let eventTypes: [CGEventType] = [
            .keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved,
            .leftMouseDragged, .rightMouseDragged, .scrollWheel
        ]
        return eventTypes
            .map {
                CGEventSource.secondsSinceLastEventType(
                    .combinedSessionState,
                    eventType: $0
                )
            }
            .min() ?? 0
    }
}
