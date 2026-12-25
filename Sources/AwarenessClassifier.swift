import Foundation

/// Decides what the person is doing. The app itself is the best evidence, so it is
/// looked up first. Words on the screen only count where the app says too little:
/// the page in a browser, the file in an office suite, the last build or test run
/// in a coding app. A chat that mentions a meeting is still a chat.
enum AwarenessClassifier {
    /// Without input for this long, the person has probably left.
    static let idleLimit: TimeInterval = 5 * 60
    /// Meetings and videos need no input, so the pet waits longer.
    static let watchingIdleLimit: TimeInterval = 30 * 60

    /// What to know about an app before looking any closer. Only coding apps and
    /// browsers are worth a picture: a chat, a letter, or an app the pet has never
    /// heard of is not read, however long it is open.
    static func profile(appName: String, bundleIdentifier: String) -> (isWork: Bool, evidence: WindowEvidence?) {
        guard let app = app(appName, bundleIdentifier) else { return (false, .title) }
        let evidence: WindowEvidence?
        switch app.scene {
        case .coding: evidence = .text
        case .browsing: evidence = .addressBar
        case .messaging: evidence = .title
        case .writing where app.opensEveryDocument: evidence = .title
        default: evidence = nil
        }
        return (longWork[app.scene] != nil, evidence)
    }

    static func classify(
        appName: String,
        bundleIdentifier: String,
        windowTitle: String,
        ocrText: String,
        idleSeconds: TimeInterval,
        activeDuration: TimeInterval,
        hour: Int
    ) -> PetScene {
        let title = withoutLookalikes(windowTitle.lowercased())
        let known = app(appName, bundleIdentifier)

        var scene = known?.scene ?? .companion
        switch known?.scene {
        case .coding:
            scene = latestResult(in: "\(windowTitle)\n\(ocrText)") ?? scene
        case .writing where known?.opensEveryDocument == true:
            scene = documents.first { $0.words.last(in: "\(title)\n\(normalized(appName))") != nil }?.scene ?? scene
        case .messaging where callWindow.last(in: title) != nil:
            scene = .meeting
        case .browsing, nil:
            scene = page(title: title, appName: normalized(appName), text: ocrText.lowercased()) ?? scene
        default:
            break
        }

        let watching = scene == .meeting || scene == .entertainment
        if idleSeconds >= (watching ? watchingIdleLimit : idleLimit) { return .away }

        if let known, known.scene != .browsing,
           let limit = longWork[scene], activeDuration >= limit {
            return .jailWork
        }

        let isLateNight = hour >= 23 || hour < 6
        if isLateNight, scene == known?.scene ?? .companion,
           [.companion, .browsing, .jailWork, .breakTime].contains(scene) {
            return .lateNight
        }
        return scene
    }

    // MARK: - Apps

    private struct App {
        let scene: PetScene
        /// Lowercase. A trailing "*" also accepts anything that follows.
        let identifiers: [String]
        /// Lowercase and complete, because a piece of a name proves nothing: "Line"
        /// is a messenger, "Command Line Tools" is not.
        let names: [String]
        var opensEveryDocument = false
    }

    private static let longWork: [PetScene: TimeInterval] = [
        .coding: 75 * 60, .spreadsheet: 50 * 60, .writing: 60 * 60
    ]

    private static let apps: [App] = [
        App(scene: .coding, identifiers: [
            "com.apple.dt.xcode", "com.microsoft.vscode*", "com.todesktop.230313mzl4w4u92", "com.openai.codex",
            "com.openai.chat", "com.anthropic.claudefordesktop", "com.apple.terminal", "com.googlecode.iterm2",
            "dev.warp.*", "com.mitchellh.ghostty", "com.github.wez.wezterm", "net.kovidgoyal.kitty", "org.alacritty",
            "dev.zed.*", "com.sublimetext.*", "com.jetbrains.*", "com.google.android.studio*", "com.trae.*",
            "com.github.githubclient", "com.danpristupov.fork", "com.fournova.tower*"
        ], names: [
            "xcode*", "visual studio code*", "vscode*", "cursor", "codex", "claude", "chatgpt", "terminal", "终端",
            "iterm*", "warp", "ghostty", "wezterm", "kitty", "alacritty", "zed", "sublime text*", "intellij idea*",
            "pycharm*", "webstorm*", "android studio*", "windsurf*", "trae*", "github desktop", "微信开发者工具*"
        ]),
        App(scene: .meeting, identifiers: [
            "us.zoom.xos", "com.microsoft.teams*", "com.apple.facetime", "cisco-systems.spark", "com.tencent.meeting*"
        ], names: [
            "zoom.us", "zoom", "zoom workplace", "microsoft teams*", "facetime*", "webex*", "google meet",
            "腾讯会议*", "tencentmeeting", "tencent meeting", "voov meeting", "飞书会议*", "钉钉会议*"
        ]),
        App(scene: .finance, identifiers: [
            "com.bloomberg*", "com.tradingview.*", "cn.com.10jqka.*", "com.wind.*", "com.apple.stocks"
        ], names: [
            "bloomberg*", "tradingview*", "wind", "wind金融终端*", "wind 金融终端*", "万得*", "同花顺*", "东方财富*",
            "interactive brokers*", "ibkr*", "trader workstation*", "refinitiv*", "lseg workspace*", "富途*",
            "futubull", "moomoo", "老虎证券*", "tiger trade*", "雪球*", "stocks", "股市"
        ]),
        App(scene: .spreadsheet, identifiers: ["com.microsoft.excel", "com.apple.iwork.numbers"],
            names: ["microsoft excel*", "numbers*", "libreoffice calc*"]),
        App(scene: .presentation, identifiers: ["com.microsoft.powerpoint", "com.apple.iwork.keynote"],
            names: ["microsoft powerpoint*", "keynote*"]),
        App(scene: .writing, identifiers: ["org.libreoffice.*", "com.kingsoft.wpsoffice.*"],
            names: ["wps office*", "wpsoffice*", "libreoffice", "onlyoffice*"], opensEveryDocument: true),
        App(scene: .writing, identifiers: [
            "com.microsoft.word", "com.apple.iwork.pages", "com.apple.notes", "com.apple.textedit",
            "abnerworks.typora", "md.obsidian", "notion.id", "com.lukilabs.lukiapp", "com.electron.logseq",
            "com.evernote.evernote"
        ], names: [
            "microsoft word*", "pages*", "notes", "备忘录", "textedit", "文本编辑", "ulysses", "obsidian", "typora",
            "bear", "notion", "craft", "scrivener*", "logseq", "evernote*", "印象笔记*", "有道云笔记*", "语雀*"
        ]),
        App(scene: .reading, identifiers: [
            "com.apple.preview", "com.apple.ibooksx", "net.kovidgoyal.calibre", "com.calibre-ebook.*",
            "com.readdle.pdfexpert-mac", "com.adobe.reader", "com.adobe.acrobat*", "net.sourceforge.skim-app.skim"
        ], names: [
            "preview", "预览", "books", "图书", "kindle", "amazon kindle", "calibre*", "pdf expert*",
            "adobe acrobat*", "skim", "微信读书*"
        ]),
        App(scene: .research, identifiers: ["org.zotero.zotero"], names: ["zotero*", "mendeley*", "endnote*"]),
        App(scene: .design, identifiers: [
            "com.figma.desktop", "com.bohemiancoding.sketch3", "com.adobe.photoshop*", "com.adobe.illustrator*",
            "com.canva.*", "org.blenderfoundation.blender", "com.apple.freeform"
        ], names: [
            "figma*", "sketch", "adobe photoshop*", "adobe illustrator*", "adobe indesign*", "affinity*",
            "pixelmator*", "canva*", "blender*", "freeform", "无边记"
        ]),
        App(scene: .messaging, identifiers: [
            "com.tinyspeck.slackmacgap", "com.hnc.discord*", "com.apple.mobilesms", "com.tencent.xinwechat",
            "com.tencent.qq", "com.tencent.weworkmac", "ru.keepcoder.telegram", "com.tdesktop.telegram",
            "net.whatsapp.whatsapp", "com.electron.lark", "com.larksuite.*", "com.bytedance.lark*",
            "com.alibaba.dingtalkmac", "org.whispersystems.signal-desktop"
        ], names: [
            "slack", "discord*", "messages", "信息", "wechat", "微信", "企业微信", "qq", "telegram*", "whatsapp*",
            "line", "飞书", "feishu", "lark", "larksuite", "钉钉", "dingtalk", "signal", "messenger"
        ]),
        App(scene: .email, identifiers: [
            "com.apple.mail", "com.microsoft.outlook", "org.mozilla.thunderbird", "com.readdle.sparkdesktop*",
            "com.mimestream.mimestream", "com.netease.macmail"
        ], names: [
            "mail", "邮件", "microsoft outlook*", "thunderbird", "spark", "spark desktop", "mimestream", "airmail*",
            "foxmail", "网易邮箱大师", "gmail"
        ]),
        App(scene: .music, identifiers: [
            "com.apple.music", "com.spotify.client", "com.netease.163music", "com.tencent.qqmusicmac"
        ], names: [
            "music", "音乐", "spotify", "neteasemusic", "网易云音乐", "qqmusic", "qq音乐", "酷狗音乐*", "酷我音乐*",
            "汽水音乐*"
        ]),
        App(scene: .entertainment, identifiers: [
            "com.apple.tv", "com.colliderli.iina", "org.videolan.vlc", "com.bilibili.*"
        ], names: [
            "tv", "iina", "vlc*", "bilibili*", "哔哩哔哩*", "netflix", "爱奇艺*", "腾讯视频*", "优酷*", "芒果tv*", "抖音*"
        ]),
        App(scene: .gaming, identifiers: [
            "com.valvesoftware.steam*", "com.riotgames.*", "net.battle.*", "com.blizzard.*", "com.apple.games",
            "com.apple.chess"
        ], names: [
            "steam", "epic games*", "battle.net*", "minecraft*", "league of legends*", "英雄联盟*", "genshin impact*",
            "原神*", "world of warcraft*", "魔兽世界*"
        ]),
        App(scene: .browsing, identifiers: [
            "com.apple.safari*", "com.google.chrome*", "company.thebrowser.*", "org.mozilla.firefox*",
            "com.microsoft.edgemac*", "com.brave.browser*", "com.operasoftware.opera*", "com.vivaldi.vivaldi*",
            "app.zen-browser.zen", "com.kagi.kagimacos*", "com.duckduckgo.macos.browser", "org.chromium.chromium"
        ], names: [
            "safari*", "google chrome*", "chromium", "arc", "dia", "firefox*", "microsoft edge*", "brave browser*",
            "opera*", "vivaldi*", "zen", "zen browser", "orion", "duckduckgo", "夸克*", "qq浏览器*", "360安全浏览器*"
        ]),
        App(scene: .jailWork, identifiers: [
            "com.apple.ical", "com.apple.reminders", "com.culturedcode.thingsmac", "com.todoist.mac.todoist",
            "com.omnigroup.omnifocus*", "com.ticktick.task.mac", "com.cron.electron"
        ], names: [
            "calendar", "日历", "reminders", "提醒事项", "things", "todoist", "omnifocus*", "ticktick", "滴答清单*",
            "notion calendar", "fantastical*"
        ]),
        App(scene: .breakTime, identifiers: [
            "com.apple.finder", "com.apple.launchpad.launcher", "com.apple.apps.launcher", "com.apple.systempreferences"
        ], names: ["finder", "访达", "launchpad", "启动台", "system settings", "系统设置", "系统偏好设置"])
    ]

    private static func app(_ appName: String, _ bundleIdentifier: String) -> App? {
        let name = normalized(appName), identifier = bundleIdentifier.lowercased()
        return apps.first { $0.identifiers.contains { matches(identifier, $0) } }
            ?? apps.first { $0.names.contains { matches(name, $0) } }
    }

    /// WhatsApp's name starts with an invisible direction mark.
    private static func normalized(_ appName: String) -> String {
        appName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    }

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        pattern.hasSuffix("*") ? value.hasPrefix(pattern.dropLast()) : value == pattern
    }

    // MARK: - Pages in a browser

    private static let sites: [(scene: PetScene, words: Words, hosts: [String])] = [
        (.music, Words("youtube music", "spotify", "apple music", "网易云音乐", "qq音乐"),
         ["music.youtube.com", "open.spotify.com", "music.apple.com", "music.163.com", "y.qq.com"]),
        (.entertainment, Words(
            "youtube", "bilibili", "哔哩哔哩", "netflix", "disney+", "youku", "优酷", "爱奇艺", "腾讯视频", "芒果tv",
            "twitch", "抖音"
        ), [
            "youtube.com", "bilibili.com", "netflix.com", "disneyplus.com", "youku.com", "iqiyi.com", "v.qq.com",
            "mgtv.com", "twitch.tv", "douyin.com"
        ]),
        (.shopping, Words(
            "taobao", "淘宝", "淘宝网", "tmall", "天猫", "jd.com", "京东", "amazon.com", "amazon.cn", "亚马逊", "拼多多",
            "小红书商城"
        ), [
            "taobao.com", "tmall.com", "jd.com", "pinduoduo.com", "amazon.com", "amazon.cn", "amazon.co.jp",
            "amazon.co.uk", "amazon.de"
        ]),
        (.research, Words(
            "arxiv", "google scholar", "google 学术搜索", "semantic scholar", "researchgate", "jstor", "ssrn", "pubmed",
            "知网", "中国知网", "万方"
        ), [
            "arxiv.org", "scholar.google.com", "semanticscholar.org", "researchgate.net", "jstor.org", "ssrn.com",
            "pubmed.ncbi.nlm.nih.gov", "cnki.net", "wanfangdata.com.cn"
        ]),
        (.email, Words("gmail", "- outlook$", "qq邮箱", "网易邮箱"),
         ["mail.google.com", "outlook.live.com", "outlook.office.com", "mail.qq.com", "mail.163.com"]),
        (.meeting, Words("google meet", "zoom meeting", "腾讯会议", "飞书会议", "钉钉会议", "webex", "microsoft teams"),
         ["meet.google.com", "teams.microsoft.com"]),
        (.finance, Words(
            "tradingview", "bloomberg", "yahoo finance", "interactive brokers", "同花顺", "东方财富", "东方财富网", "雪球",
            "富途", "老虎证券", "万得"
        ), [
            "tradingview.com", "bloomberg.com", "finance.yahoo.com", "10jqka.com.cn", "eastmoney.com", "xueqiu.com"
        ]),
        (.spreadsheet, Words("google sheets", "google 表格"), []),
        (.presentation, Words("google slides", "google 幻灯片"), []),
        (.writing, Words("google docs", "google 文档", "overleaf"), []),
        (.reading, Words("微信读书"), ["weread.qq.com"])
    ]

    /// Weaker than a site, so these only count in a title.
    private static let topics: [(scene: PetScene, words: Words)] = [
        (.meeting, Words("会议中", whole: true)),
        (.finance, Words("行情", "market data")),
        (.shopping, Words("购物车", "shopping cart")),
        (.email, Words("收件箱", "inbox")),
        (.research, Words("论文", "research paper"))
    ]

    private static let documents: [(scene: PetScene, words: Words)] = [
        (.spreadsheet, Words(".xlsx", ".xls", ".csv", ".et", ".ods", "libreoffice calc")),
        (.presentation, Words(".pptx", ".ppt", ".dps", ".odp", "libreoffice impress", "演示文稿", "幻灯片")),
        (.reading, Words(".pdf", ".epub", "电子书", "阅读器"))
    ]

    /// The call itself, not a chat that is called "公司视频会议通知群".
    private static let callWindow = Words("飞书会议", "钉钉会议", "会议中", "视频会议", whole: true)

    private static func page(title: String, appName: String, text: String) -> PetScene? {
        // A page names its site last: "How to write a research paper - YouTube".
        // A site installed as an app has nothing but its own name.
        for candidate in [title, appName] {
            let found = sites.compactMap { site in site.words.last(in: candidate).map { (site.scene, $0) } }
            if let site = found.max(by: { $0.1 < $1.1 }) { return site.0 }
        }
        if let host = address(in: text) {
            let found = sites.compactMap { site in
                site.hosts.filter { host == $0 || host.hasSuffix("." + $0) }.map(\.count).max().map { (site.scene, $0) }
            }
            if let site = found.max(by: { $0.1 < $1.1 }) { return site.0 }
        }
        return (documents + topics).first { $0.words.last(in: title) != nil }?.scene
    }

    /// The host, then either a path or the end of the field.
    private static let addressPattern = regex(
        "^(?:\\S{1,4} )*(?:https?://)?((?:[a-z0-9-]+\\.)+[a-z]{2,})(?::[0-9]+)?(?:(/)|(?: \\S{1,3})*$)"
    )

    /// An address fills its whole field, next to an icon at most. Other tabs name sites as
    /// well, as in "Amazon.com: Desk Lamp", and so do links and bookmarks.
    private static func address(in text: String) -> String? {
        let addresses = text.split { $0 == "\t" || $0.isNewline }.compactMap { field -> (host: String, hasPath: Bool)? in
            let field = String(field)
            guard let match = addressPattern.firstMatch(in: field, range: NSRange(field.startIndex..., in: field)),
                  let host = Range(match.range(at: 1), in: field) else { return nil }
            return (String(field[host]), match.range(at: 2).location != NSNotFound)
        }
        // A narrow tab may cut its title down to a bare name, but not to a path.
        return (addresses.first { $0.hasPath } ?? addresses.first)?.host
    }

    // MARK: - Build and test results

    /// "1,204", but not the "5," of "Tests run: 5, Failures: 0".
    private static let some = "(?<![0-9.])[1-9][0-9]*(?:,[0-9]{3})*(?![0-9])"
    /// Neither the start of a time nor of a code like 0x80070005.
    private static let zero = "0(?![0-9]|x[0-9a-f]|[:.][0-9])"
    /// Vision takes a slashed zero for one of these signs as well, or for two in a row. They
    /// only mean zero between a tool's words: at the start of a line, "•" begins a list.
    private static let none = "(?:(?<![0-9.])\(zero)(?: [)|il](?= ))?"
        + "|[obdpqe@ø•②](?=(?: [)|il])? (?-i:fail|errors?\\b|tests? fail|□))(?<=(?:[,;(|，；（] {0,8}|\\bwith ).)(?: [)|il])?"
        + "|[obdpqe@ø•②](?=\\s*(?:$|[\\t,;，；]))(?<=(?:\\bfail {1,4}|\\b(?:failed|failures|errors)(?:[:：] {0,8}| )).)"
        + "|\(start)[obdpqe@ø•②](?= (?-i:failures?|errors?), [0-9]))"
    private static let tests = "(?:(?:tests?|checks?|examples?|specs?|suites?) )?"
    /// A row of the window can have several columns, with a tab between them.
    private static let start = "(?:^|\\t)[^\\w\\t]*", end = "\\s*(?:$|\\t)"

    /// Every result has one of these words. Few lines of a window do.
    private static let keyword = regex(
        "fail|err|pass|exit code|fatal|fault|traceback|exception|panic|no module|\\bran |\\bok\\b|succe|buil[dt]|target\\(s\\)"
            + "|失败|错|异常|通过|成功|完成", .caseInsensitive
    )

    /// What only a tool prints.
    private static let breakdown = regex([
        ":[0-9]+: (?:fatal )?error:", "\\([0-9]+(?:,[0-9]+)?\\): (?:fatal )?error\\b", "\\berror\\[e[0-9]+\\]", "\\berror (?:ts|cs)[0-9]+:",
        "\\berror: (?:could not|cannot|failed|no such|unable|aborting|fatalerror)\\b", "\(start)error: .*\\b(?:failed|exited)\\b",
        "\\berror during build\\b", "\\b(?:command failed|process (?:completed|finished)) with exit code \(some)",
        "\\bfatal: (?!(?:true|false|nil|null|bool(?:ean)?)\\b)", "\\bfatal error:", "\\bsegmentation fault\\b",
        "\\btraceback \\(most recent", "\\bexception in thread\\b", "\\bpanicked at\\b", "\\bpanic: runtime error\\b",
        "\\b(?:uncaught|unhandled) \\w*(?:exception|error)\\b", "\\bno module named\\b", "\\bcompilation failure\\b",
        "\\bnpm err(?:!|or (?:code|errno|path|command)\\b)", "\\] (?:error|错误) \(some)",
        "[:：][0-9]+[:：] ?(?:致命)?错误[:：]", "致命错误[:：]", "(?:未捕获|未处理|未经处理)的?异常[:：]",
        // Not every FAILED: source code has them, too.
        "(?-i:\\bBUILD FAILURE\\b|\\b(?:BUILD|TESTS?) FAILED\\b|\\*\\* [A-Z ]+ FAILED|--- FAIL:|\\bERROR in \\S|\(start)FAIL\\b(?!['\",]| =)"
            + "|\(start)FAILED(?: \\(|:? +\\S*[/.:]\\S|\(end))|\\[ *FAILED *\\]|(?:\\.\\.\\.|…|result:) ?FAILED\\b"
            + "|> .+ FAILED\(end)|\\bFAILED in [0-9])"
    ].joined(separator: "|"), .caseInsensitive)

    /// What people say as well, so the words around it count.
    private static let failure = regex([
        "\(some) ?\(tests)(?:fail|failed|failures?|failing)\\b", "\\bfail +\(some)\(end)",
        "(?:\(start)|\\(|\\b(?:passed|failed|failures?|found|with|and),? )\(some) errors?\\b",
        "\\b(?:failed|failures|errors)(?::\\s*\(some)| \(some),)",
        "\\b(?:build|compilation|tests?|deployment) failed\\b(?! out of)", "\\bfailed to compile\\b", "报错(?:了|[:：] ?\\S)",
        "失败(?:数|用例|测试)?[:：]?\\s*\(some)(?! ?次)",
        "\(some) ?(?:个|项|条)?(?:测试|用例|检查)?(?:失败|未通过|没有?通过|不通过)",
        "(?:编译|构建|测试|部署|运行|生成|打包|安装)(?:失败|出错)(?![:：]? ?\(zero))(?! ?(?:时|后|的|就|则|会|也|或|和|率|原因|处理|重试|通知))",
        "测试(?:未|没有?|不)(?:全部)?通过", "(?:有|发现|共|[，,:：\\s]|^)\(some) ?个错误", "(?:发生|出现|抛出)了?(?:未知|意外)?异常[:：]"
    ].joined(separator: "|"), .caseInsensitive)

    private static let success = regex([
        "\(some) \(tests)(?:pass|passed|passing)\\b", "\\bfail +\(none)\(end)",
        "\(none) ?\(tests)(?:fail|failed|failures?|failing|errors?)\\b",
        "\\b(?:failed|failures|errors)(?::\\s*\(none)| \(none),)",
        "\\bran \(some) tests? in [0-9]", "\\bok \\(\(some) tests?,", "\(start)ok\\s+\\S+\\s+(?:[0-9.]+s\\b|\\(cached\\))",
        "失败(?:数|用例|测试)?[:：]?\\s*\(none)", "\(none) ?(?:个|项|条)?(?:测试|用例|检查)?失败", "\(none) ?个错误",
        "\\bbuild (?:succeeded|successful|success|completed?|finished successfully)\\b", "\\bbuilt in [0-9.]+ ?m?s\\b",
        "\\btests? succeeded\\b", "\\btest run successful\\b", "\\*\\* [a-z ]+ succeeded", "\\[ *PASSED *\\] \(some) tests?\\b",
        "\\bfinished\\b.{0,60} target\\(s\\) in [0-9]",
        "\\b(?:successfully built|compiled successfully)\\b", "\\b(?:tests?|checks) passed\\b",
        "(?:编译|构建|部署|生成|打包)(?:成功|完成)", "已(?:成功|完成)(?:编译|构建|部署|生成|打包)", "(?:测试|用例)(?:[，,] ?)?(?:已|均|都|全部)*通过"
    ].joined(separator: "|"), .caseInsensitive)

    // In these patterns, "□" stands for the result.

    /// The rest of the same part of a sentence.
    private static let near = "[^，。；：！？、,;:!?\\t.]*(?:\\.(?!\\s)[^，。；：！？、,;:!?\\t.]*)*"
    private static let ifs = "(?:\\b(?:if|when|whenever|unless|whether|in case|once|assuming)\\b"
        + "|如果|假如|假设|要是|一旦|万一|除非|每次|每当|当(?!前)|若(?!干)|防止|避免|以防|是否)"
    /// Words that change nothing between "no" or "fixed" and the failure.
    private static let fillers = "(?:[了过的会再还能被让有是好掉完这那 ]|任何|出现|发生|看到|遇到|发现|导致|上次|剩下|其余"
        + "|\\b(?:the|any|all|an?|these|those|my|your|our|its|of|more|last|remaining)\\b)*"

    /// Source code and quotations: in quotes, in braces, in a list, in a comment, a name, or
    /// the title of a commit behind its number.
    private static let code = [
        "(?:^|[\\s(\\[{,:=|])[a-z]?(?:\"[^\"\\t]*|'[^'\\t]*|`[^`\\t]*)□", "“[^”\\t]*□", "\\{[^}\\t]*□", "(?:^|\\s)(?://|/\\*)\\s.*□",
        "\\becho\\b.*□", "□\\.[a-z]", "□: ?[\\w\\[\\], |.]+ = ", "□ ?(?:[-+*/!]?=|={2,3}) *[^\\s=]",
        "\(start)(?:[0-9]+\\s+)?(?:\\w+[\"']?\\s*[:=][^\\t]*)?□[^\\t]*,\(end)", "(?:^|[\\s\\[])(?=[0-9]*[a-f])[0-9a-f]{7,12}\\]? [^\\t]*□"
    ]
    private static let isCode = regex(code.joined(separator: "|"), .caseInsensitive)

    /// It did not happen, it may, or it is repaired.
    private static let noFailure = regex((code + [
        "\(ifs)\(near)□", "(?:\\b(?:why|where|previously)\\b|怎么|为什么|为何|之前|原来)\(near)□", "[、或]□|□[、或]",
        "□(?: before\\b|了?(?:就|的话)|\(near)(?:吗|怎么办|[?？]))",
        "(?:\\b(?:no|not|never|without|after)\\b|n't\\b|\(none)|[没沒不未無无免零会]|别(?!的)|可能|常见)\(fillers)□",
        "(?:\\b(?:fix|resolv|avoid|prevent|handl|catch)[a-z]*|\\b(?:ignore|ignoring)|修复|修好|修掉|解决|处理|忽略|消除|模拟)\(fillers)□",
        "\(start)(?:fix(?:e[sd])?(?:\\([^()\\t]*\\))?!?|修复|修正)[:：]\(near)□",
        "□\(near)(?:(?<!需要|待|要|未|没|无法)(?:修复|修好|解决|搞定)|(?<!be |not )\\b(?:fixed|resolved|gone|now pass)\\b)"
    ]).joined(separator: "|"), .caseInsensitive)

    /// It is a condition, a wish, or a question.
    private static let noSuccess = regex((code + [
        "\(ifs)\(near)□", "[、或]□|□[、或]", "(?:\\b(?:after|until|make sure|ensure|verify|should|must|need)\\b|确保|保证|直到|需要|应该|希望)\(near)□",
        "(?:\\b(?:no|not|never|without)\\b|n't\\b|[没沒不未無无])\(near)□", "等(?:到|待)?(?:所有|全部|[0-9 个项])*□",
        "□(?:了?(?:之|以)?后|的话|时|率|再|才|就| before\\b)", "□\(near)(?:吗|[?？])"
    ]).joined(separator: "|"), .caseInsensitive)

    /// The lowest line is the newest. Within a line a failure wins, because test
    /// runners print "1 failed, 5 passed".
    private static func latestResult(in text: String) -> PetScene? {
        // Playwright starts with "1 failed" and its names, and ends with "4 passed (3.2s)".
        var hasPassed = false
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            let line = String(line)
            guard matches(line, keyword) else { continue }
            if states(line, breakdown, unless: isCode) || states(line, failure, unless: noFailure) {
                return hasPassed && !matches(line, failedAlone) ? .success : .debugging
            }
            guard states(line, success, unless: noSuccess) else { continue }
            if hasPassed || !matches(line, passedAlone) { return .success }
            hasPassed = true
        }
        return hasPassed ? .success : nil
    }
    private static let passedAlone = regex("^\\W*[0-9]+ passed(?: \\([0-9.]+m?s\\))?\\s*$")
    private static let failedAlone = regex("^\\W*[0-9]+ failed\\s*$")

    /// Whether a line of a window is worth a second look, because its numbers matter. Behind
    /// a Chinese comma, a slashed zero may become the first letter of the next word.
    static func countsFailures(_ line: String) -> Bool { matches(line, counts) }
    private static let counts = regex("\\b[oq]?(?:fail|failed|failures?|failing|errors)\\b", .caseInsensitive)

    private static func matches(_ line: String, _ pattern: NSRegularExpression) -> Bool {
        pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    /// True if the line names a result, and nothing around it takes that back.
    private static func states(_ line: String, _ result: NSRegularExpression, unless excuse: NSRegularExpression) -> Bool {
        result.matches(in: line, range: NSRange(line.startIndex..., in: line)).contains { match in
            let line = (line as NSString).replacingCharacters(in: match.range, with: "□") as NSString
            let start = max(0, match.range.location - 120), end = min(line.length, match.range.location + 120)
            return excuse.firstMatch(
                in: line as String, options: [.withoutAnchoringBounds, .withTransparentBounds],
                range: NSRange(location: start, length: end - start)
            ) == nil
        }
    }

    // MARK: - Words

    /// Places that contain a keyword by accident: 南京东路 and 北京东站 are not the shop
    /// 京东, and 国家会议中心 is not a meeting.
    private static let lookalikes = regex("[南北东]京东|会议中心")

    private static func withoutLookalikes(_ text: String) -> String {
        lookalikes.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are constants, and the tests build every one of them.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// Finds whole words: "arxiv" but not "marxivism". Chinese has no spaces, so
    /// only ASCII letters and digits count as neighbors, unless `whole` asks for more.
    /// A trailing "$" only accepts the end of the text.
    private struct Words {
        private let pattern: NSRegularExpression

        init(_ words: String..., whole: Bool = false) {
            func isASCIIWord(_ character: Character?) -> Bool {
                character.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false
            }
            let neighbor = whole ? "[\\p{L}\\p{N}]" : "[a-z0-9]"
            pattern = AwarenessClassifier.regex(words.map { word in
                let isLast = word.hasSuffix("$"), word = isLast ? String(word.dropLast()) : word
                return (whole || isASCIIWord(word.first) ? "(?<!\(neighbor))" : "")
                    + NSRegularExpression.escapedPattern(for: word)
                    + (isLast ? "$" : whole || isASCIIWord(word.last) ? "(?!\(neighbor))" : "")
            }.joined(separator: "|"))
        }

        /// Where the last match ends.
        func last(in text: String) -> Int? {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).last.map { NSMaxRange($0.range) }
        }
    }
}
