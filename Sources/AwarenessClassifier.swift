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
    private static let none = "(?<![0-9.])0(?![0-9]|x[0-9a-f]|[:.][0-9])"
    private static let tests = "(?:(?:tests?|checks?|examples?|specs?|suites?) )?"
    /// As in "0 of 24 tests failed", "3/5 passed".
    private static let outOf = "(?: (?:out )?of (?:the )?| ?/ ?)"
    /// A row of the window can have several columns, with a tab between them.
    private static let start = "(?:^|\\t)(?! {0,12}//)[^\\w\\t\"'`“]*", end = "\\s*(?:$|\\t)"
    /// The number before it is all of the count.
    private static let stop = "(?=\\s*(?:$|[\\t,;|)]))"

    /// Every result has one of these words. Few lines of a window do.
    private static let keyword = regex(
        "fail|err|pass|exit code|fatal|fault|traceback|exception|panic|no module|\\bran |\\bok\\b|succe|buil[dt]|target ?\\("
            + "|失败|挂了|错|异常|通过|成功|完成", .caseInsensitive
    )

    /// What only a tool prints.
    private static let breakdown = regex([
        ":[0-9]+: ?(?:fatal )?error:", "\\([0-9]+(?:, ?[0-9]+)?\\): ?(?:fatal )?error\\b", "\\berror ?\\[e[0-9@]+\\]?:", "\\berror (?:ts|cs)[0-9]+:",
        "\\berror: ?(?:could not|cannot|failed|no such|unable|aborting|fatalerror)\\b", "\(start)error: ?.*\\b(?:failed|exited)\\b",
        "\\berror during build\\b", "\\blinker command failed\\b", "\\b(?:command failed|process (?:completed|finished|terminated)) with exit code:? \\W{0,3}\(some)",
        "\\bfatal: ?(?! ?(?:true|false|nil|null|bool(?:ean)?)\\b)", "\\bfatal error:", "\\bsegmentation fault\\b",
        "\\btraceback ?[(il|]? ?most recent", "\\bexception in thread\\b", "\\bpanicked at\\b", "\\bpanic: ?runtime error\\b",
        "\\b(?:uncaught|unhandled) \\w*(?:exception|error)\\b", "\\bno module named\\b", "\\bcompilation failure\\b",
        "\\bnpm err(?:[!:]|or (?:code|errno|path|command)\\b)", "\\] ?(?:error|错误) \(some)", "\\*\\*\\* [^\\t]{0,80}\\b(?:error|错误) \(some)",
        ":[0-9]+: ?(?:致命)?错误:", "致命错误:", "(?:未捕获|未处理|未经处理)的?异常:",
        // Not every FAILED: source code has them, too.
        "(?-i:\\bBUILD FAILURE\\b|\\b(?:BUILD|TESTS?) FAILED\\b|\\*\\* [A-Z ]+ FAILED|--- FAIL:|\\bERROR in(?: \\S|[.•])|\(start)FAIL(?:\\b(?!['\",]| =|:?\\s*\(none))|[a-z])"
            + "|\(start)FAILED(?: ?\\(|:? +\\S*[/.:]\\S|\(end))"
            // With so much room around them, brackets are read as other signs.
            + "|\\[ *FAILED *\\]|\(start)(?:[LIl1] )?FAILED ?[\\]|)LIl1](?:\\s|$)|(?:[.•]\\.\\.|…|result:) ?FAILED\\b"
            + "|> .+ FAILED\(end)|::\\S+ FAILED\\b|\\bFAILED in [0-9])"
    ].joined(separator: "|"), .caseInsensitive)

    /// In "Passed: 5 Failed: 0", the five does not belong to the word behind it.
    private static let ofItsOwn = "(?!:\\s*[0-9]|\\s+\(none)\(stop))"
    /// "2 errors" may stand behind them.
    private static let neighbors = "(?:passed|failed|failures?|found|with|and|was|were|errors|warnings?|warning\\(s\\))"
    /// Not "in case of a failure", "the notification about a failure", and so on.
    private static let itself = "(?! ?(?:时|[之以]?后|的|就|则|会|也|都|再|才|或|和|与|以?及|率|这"
        + "|原因|处理|重试|自动|通知|告警|提醒|日志|次数|场景|页面))"

    /// Between a test and its failure.
    private static let still = "(?:(?:is|are|has|have|still|again|now|just|currently) )"
    private static let again = "(?:[又仍再]|还(?![没未])|[仍依]然|依旧|还是|再次|全部?|都|均)*"

    /// What people say as well, so the words around it count.
    private static let failure = regex([
        "\(some) ?\(tests)(?:fail|failed|failures?|failing)\\b\(ofItsOwn)(?! (?:login|attempt))", "(?<![\\w-])fail:? +\(some)\(end)",
        "(?:\(start)|(?<=[(:/\\]] {0,4}|\\b\(neighbors),? {1,12}))\(some) errors?(?:\\(s\\))?(?!\\w)",
        "(?<![\\w-])(?:failed|failures|errors)(?::\\s*\(some)| \(some)\(stop))",
        "(?<=\\band |, )\(some) fails? (?:[l1]ocally|remotely|to build)\\b", "(?<=, )\(some) remaining(?=\\))",
        "\\b(?:build|compilation|tests?|deployment) \(still)*failed\\b(?! out of)", "\\bfailed to compile\\b", "报错(?:了|: ?\\S)",
        "\(sentence)(?:(?:and|now|then|finally|also|so now),? ){0,2}all (?:the )?(?:tests|checks|specs) \(auxiliary)fail(?:ed)?\\b",
        "\(some) (?:tests?|checks?|examples?|specs?|suites?) \(still)+fail(?:ed|ing)?\\b", "\\b(?:build|compilation|tests?|deployment) (?:\(still)+failing|still fails?)\\b",
        "\\bbuild (?:completed|finished) (?:with (?:(?:\(some) )?(?:errors?|failures?)\\b|exit code \(some))|unsuccessfully\\b)",
        "(?:编译|构建|部署|打包)完成,? ?(?:但|不过)(?:[是还仍]|仍然)*(?:有|存在|出现)[^,。]{0,6}(?:错误|报错)",
        "警告:?\\s*[0-9]+[,;]?\\s*错误:?\\s*\(some)",
        "失败(?:数|用例|测试)?:?\\s*\(some)(?! ?次)",
        // In "通过 5 失败 0", the five does not belong to the word behind it, either.
        "(?<!(?:通过|成功|跳过|忽略|警告): {0,3}|(?<![0-9个项条] ?)(?:通过|成功|跳过|忽略|警告) {0,3})\(some) ?(?:个|项|条)?(?:测试|用例|检查)?\(again)(?:失败|未通过|没有?通过|不通过)",
        "(?:编译|构建|测试|部署|运行|生成|打包|安装)\(again)(?:失败|出错)(?!:? ?\(none))\(itself)", "测试(?:仍然?|还)有失败\(itself)",
        "(?:(?:测试|编译|构建)\(again)(?:未|没有?|不)(?:全部)?通过|(?:编译|构建|部署|打包)\(again)(?:未|没有?|不)成功)\(itself)",
        "(?:测试|用例|编译|构建|部署|流水线|\\bci) ?\(again)挂了\(itself)", "(?:有|发现|共|[,:\\s]|^)\(some) ?个错误", "(?:发生|出现|抛出)了?(?:未知|意外)?异常:"
    ].joined(separator: "|"), .caseInsensitive)

    /// What tools print, and nobody else.
    private static let success = regex([
        "(?<!/|/ |\\bof |\\bthe )\(some) \(tests)(?:pass|passed|passing)\\b\(ofItsOwn)", "(?<![0-9./])([1-9][0-9]*)\(outOf)\\1 \(tests)passed\\b",
        "(?:\(none)|\\bnone)\(outOf)[0-9]+ \(tests)failed\\b", "\\bfail:? +\(none)(?=\\s*(?:$|[\\t|\\]]))",
        "\(none) ?\(tests)(?:fail|failed|failures?|failing|errors?)\\b",
        "\\b(?:failed|failures|errors)(?::\\s*\(none)| \(none)\(stop))",
        "\\bran \(some) tests? in [0-9]", "\\bok ?\\(\(some) tests?,", "\(start)ok\\s+\\S+\\s*(?:[0-9.]+s\\b|\\(cached\\))",
        "失败(?:数|用例|测试)?:?\\s*\(none)", "\(none) ?(?:个|项|条)?(?:测试|用例|检查)?失败", "\(none) ?个错误",
        "\\bbuild (?:(?:now |finally )?succeeded|now succeeds|succeeds now|finished (?:successfully|with exit code \(none))|success(?:ful)?(?= in [0-9]|\\s*(?:[^\\w\\s/]|$)))",
        "\\bprocess (?:completed|finished|terminated) with exit code:? \\W{0,3}\(none)",
        "\\bbuild completed?(?= successfully\\b| in [0-9]| with (?:[0-9]+ )?warnings?\\b|\\s*(?:[^\\w\\s/,]|,(?! [a-z]+ing\\b)|$))",
        "\\bbuilt in [0-9.]+ ?m?s\\b", "\\btests? succeeded\\b", "\\btest run successful\\b", "\\b100% tests passed\\b", "\\*\\* [a-z ]+ succeeded",
        "(?-i:\\bPASSED\\s*[\\])|JIl]?)\\s*\(some) tests?\\b", "\\bfinished.{0,60}target ?\\( ?s\\) in [0-9]",
        "\\b(?:successfully built|compiled successfully)\\b", allPassed, passed
    ].joined(separator: "|"), .caseInsensitive)

    /// What people say as well. With a number, somebody has counted. Without one, it has to be
    /// a sentence, or a part of one, that says nothing else.
    private static let allPassed = "\\ball [0-9]+ (?:tests|checks|specs) \(auxiliary)pass(?:ed|ing)?\\b"
        + "|\(sentence)(?:(?:and|now|then|finally|also|so now),? ){0,2}all (?:the )?(?:tests|checks|specs) \(auxiliary)pass(?:ed|ing)?\\b\(over)"
        + "|(?:测试|用例|检查|编译|构建)(?:, ?)?(?:已经?|现在|终于|都|全部|均)+通过\(ended)"
    private static let passed = "(?:\(sentence)|(?<=: {0,3}))(?:(?!\(subject))[a-z][a-z/-]* ){0,3}(?:tests?|checks|specs) (?:(?:have |now )?passed|now pass|pass now)\\b(?!:?\\s*\(none))\(over)"
        + "|(?:测试|用例|编译|构建|检查)通过\(ended)|(?:编译|构建|部署|打包)(?:已经?|现在|终于|都|全部|均)*成功\(ended)"
        + "|(?:编译|构建|部署|打包)完成(?!了?(?:,? ?(?:正在|开始|等待|准备|接下来)|:? ?[0-9./]+ ?(?:%|/)(?<!100 ?%)))\(ended)"
        + "|(?<!\\p{Han})(?:项目)?生成成功\(ended)|已成功(?:(?:编译|构建|部署|打包)(?!的)|生成(?!\\p{Han}))|已完成(?:编译|构建|部署|打包)(?!\\p{Han})"

    private static let sentence = "(?<=^[^\\w\\t]{0,20}(?:[\\[(l]x[\\])j」] {0,2})?|[\\t.!?;,] {0,3}[^\\w\\t]{0,3}|\\band )"
    private static let auxiliary = "(?:(?:now|still|have|are) )*"
    /// Behind these words comes what somebody does, thinks, or says.
    private static let subject = "(?:i|you|he|she|it|we|they|this|that|who|half|any|zero|hardly|few|fewer|of|\(doubtful)|no|not|never|if|when|whenever|once|after|before|without|echo|print|return)\\b"
    private static let over = "(?=\\s*(?:$|[^\\w\\s/]|now\\b|again\\b|in [0-9]|after [0-9]|on the first\\b|on ci\\b|locally\\b|successfully\\b|with (?:no |[0-9]+ )?warnings?\\b|[0-9]))"
    private static let ended = "(?=了?\\s*(?:$|[^\\w\\s/]|后已|100 ?%|[0-9.]+ ?(?:m?s\\b|秒|分)|[a-z]|耗时|用时|共|总|请|已|要))"
    private static let everything = regex(allPassed, .caseInsensitive)

    // In these patterns, "▣" stands for the result, "□" for one without a number of its own,
    // and "◆" for one like "failed: 0".

    /// The rest of the same part of a sentence.
    private static let near = "(?:(?! - )[^,。;:!?、—–\\t.]|\\.(?!\\s))*"
    private static let ifs = "(?:\\b(?:if|unless|whether|in case|assuming)\\b"
        + "|如果|假如|假设|要是|一旦|万一|除非|每次|每当|当(?!前)|若(?!干)|防止|避免|以防|以免|免得|是否)"
    /// Words that change nothing between "no" or "fixed" and the result.
    private static let fillers = "(?:[了过的会再还能被让有是见好掉完这那 ]|任何|一定|一个|哪个|再次|因此|出现|发生|看到|遇到|发现|提示|显示|触发|误报|报告"
        + "|导致|引起|造成|上次|一次|剩下|其余|\\b(?:the|any|all|an?|these|those|my|your|our|its|of|more|last|remaining)\\b)*"

    /// Source code and quotations: in quotes, in braces, in a list, in a comment, a name, or
    /// the title of a commit behind its number.
    private static let code = [
        "(?:^|[\\s(\\[{,:=|])[bfru]?(?:\"{1,3}[^\"\\t]*|'[^'\\t]*|`[^`\\t]*)▣",
        "[“「『《][^”」』》\\t]*▣", "”[^“”\\t]*▣[^“”\\t]*”", "\\{[^}\\t]*▣", "(?:^|\\s)(?:[/|]/[/!]?|/\\*\\*?|<!--|#define)\\s[^\\t]*▣",
        "\\becho\\b[^\\t]*▣", "▣(?:(?-i:\\.[a-z])|</)", "(?:(?-i:\\b(?:name|title|(?<!rror )message))|标题|名称|关键词): ?\(near)▣",
        "▣: ?[\\w\\[\\], |.]+ = ", "▣ ?(?:[-+*/!]?=|={2,3}) *[^\\s=]",
        "\(start)(?:[0-9]+\\s+)?(?:\\w+[\"']?\\s*[:=][^\\t,]*▣[^\\t,]*|◆),\(end)", "(?:^|\\t)\\s*\\|[^\\t]*▣[^\\t]*\\|",
        "(?:^|\\t)[^\\w\\t]*(?:\\[[^\\]\\t]{1,60} |(?:HEAD is now at|pick|reword|squash|fixup) )?(?=[0-9]*[a-f])[0-9a-f]{7,12}\\]? [^\\t]*▣"
    ]
    private static let isCode = excuse(code)

    /// It did not happen, or it may.
    private static let noFailure = excuse(code + [
        "(?:\(none)|\\bnone)\(outOf)(?:[0-9]+ ?)?▣", "\\b100% tests passed\\b[^\\t]*▣", "□/|/□", "\(none) ?(?:个|项|条)?\(fillers)□",
        // The name of a test that passed. The recognizer takes the sign before it for "•", "V", or "Y".
        "(?:^|\\t)\\s*ok [0-9]+\\b[^\\t]*▣", "(?:^|\\t)\\s*[✓✔√✅][^\\t✗✘×❌]*□",
        "(?:^|\\t)\\s*[✓✔√✅•«vy] [^\\t]*▣[^\\t]*\\([0-9.]+ ?m?s ?\\)\\s*(?:$|\\t)",
        "\(ifs)\(near)▣", "\\b(?:when|whenever|once)\\b\(fillers)▣", "[、或]▣|▣[、或]", "▣(?: before\\b|了?(?:就|的话))",
        "(?:\\b(?:no|not|never|without|after)\\b|n't\\b|[没沒不未無无免零会]|别(?!的)|[并而]非)\(fillers)▣",
        "(?:可能|常见|或许|也许|偶尔|有时|很少|容易|否则|将|像|[比例]如:?|判断|识别|认出|标记为)\(fillers)▣",
        "不(?:再|会|应|该|用|必|是|算|等于|代表|意味|表示|至于|容易|可能|能算|能说)\(near)▣",
        "(?<![0-9] )\\b(?:fixe[sd]|resolve[sd]|repaired|addressed|removed|skip|avoid|prevent|handl|catch|rerun|ignor)[a-z]*\(fillers)▣",
        "(?:(?<!正在|需要|[请要先待])(?:修[复好掉正]|改正|纠正|解决|处理|排查)|删除|跳过|忽略|消除|模拟)\(fillers)▣",
        "\(start)(?:fix(?:e[sd])?(?:\\([^()\\t]*\\))?!?|修[复正]):\(near)▣"
    ])

    /// It did happen, but somebody explains it, asks about it, or says that it is repaired.
    private static let pastFailure = excuse([
        "(?:\\b(?:why|where|previously)\\b|怎么(?!又)|为什么|为何):? ?\(near)▣", "▣(?!\(near)(?:我|\\b(?:me|I|you)\\b))\(near)(?:吗|怎么办|[?])",
        "(?:之前|原来|先前|上次)(?:[的有会曾 ]|一直|经常|老是|总是?)*▣", "(?:\\bfix(?:ing)?\\b|修[复好掉正]|解决|处理|排查)\(fillers)▣",
        "▣(?:(?!\\b(?:again|after|though|although|not|will|should|be|get|want|need)\\b|[没未待将会要需请])[^。;!?\\t.])*"
            + "(?:(?:已经?|现已|都|全部|均|刚|并)\(repaired)|\(repaired)[了完]|\\b(?:fixed|resolved|gone|now pass|pass now)\\b)"
    ])
    private static let repaired = "(?:修复|修好|修正|改正|解决|搞定)"

    /// People have too many ways to say that something has yet to succeed, or did so in the past.
    /// So in the same part of a sentence, any of these words is enough.
    private static let doubt = "(?:'ll\\b|\\b(?:\(doubtful))\\b"
        + "|[不没沒未無非让想需将请只仅差误怎]|无(?!障碍|头)|使(?!用)|(?<!主)要|应[该当]|会(?![员议话])|(?<![功性智])能|可以|必须|希望|期待|预计|争取|尽量|计划|准备|打算"
        + "|等(?:待|(?=所有|全部|测试|构建|编译|部署|打包|[ a-z0-9]))|到(?=所有|全部|测试|构建|编译|部署|打包)|(?:目标|标准|要求|条件|前提|预期)[是为]|正在|即将|确保|保证"
        + "|(?<!已)确认|识别|认出|为了|以便|几乎|部分|多数|如何|什么|假装|以为|认为|说(?!明)|提示|昨天|之前|以前|原来|原本|本来|上次|曾|最近)"
    private static let doubtful = "so(?! now\\b)|until|till|wait|waiting|await|awaiting|(?<!made )sure|ensure|verify|confirm|check (?:if|that)|should|must|needs?|want"
        + "|will|would|could|can|cannot|may|might|let|let's|get|getting|makes?|making|hope|expect|expected|try|trying|assume|pretend|goal|say|says|claims?|means?"
        + "|requires?|prints?|shows?|almost|nearly|most|some|only|none|neither|previously|yesterday"

    private static let noSuccess = excuse(code + [
        "\\b([0-9]+)\(outOf)(?!\\1\\b)[0-9]+\\)? ?(?:个|项|条)?▣", "\(none) ?(?:个|项|条)?\(fillers)□", "\(start)snapshots:[^\\t]*▣",
        "\(ifs)[^.。;!?\\t]*▣", "\(doubt)\(near)▣", "(?:\\b(?:no|not|never)\\b|n't\\b)(?:(?! and )[^,。;:!?、\\t.])*▣",
        "\\b(?:when|whenever|once|after|on|without)\\b\(fillers)▣",
        "(?:\\b(?:goal|expected|should|todo|step|criteria|definition of done|verification)\\b|目标|标准|要求|条件|前提|预期|期望|步骤|待办|验收)[^.。;:!?\\t]{0,20}: ?\(near)▣",
        // An empty box, or a step of a plan.
        "(?:^|\\t)[^\\w\\t]*(?:[\\[(l] ?[\\])j]|[口☐□]) ?\(near)▣", "(?:^|\\t)\\s*[0-9]{1,2}[.)、] ?\(near)□",
        "[、或]▣|▣[、或]", "▣了?(?:(?:之|以)?后(?!已)|的|时(?!间)|率|再|才|就|之?前|,? ?(?:但|不过|可是|只是|然而|除了|其他|其余|其实)| before\\b)",
        "▣[^.;!?\\t]*\\b(?:but|except|however|although|though|[1-9][0-9]* pending checks)\\b", "\\b[1-9][0-9]* cancelled\\b[^\\t]*▣",
        "▣(?!了? +(?:要|需要))\(near)(?:吗|[?])", "▣[^\\t]*\\bpotentially fixable\\b"
    ])

    private static func excuse(_ patterns: [String]) -> NSRegularExpression {
        regex(patterns.joined(separator: "|").replacingOccurrences(of: "▣", with: "[□■◆]"), .caseInsensitive)
    }

    /// The lowest line is the newest. Within a line a failure wins, because test
    /// runners print "1 failed, 5 passed".
    private static func latestResult(in text: String) -> PetScene? {
        var passed: String?
        for line in corrected(text).split(whereSeparator: \.isNewline).reversed() {
            var line = String(line)
            if passed != nil, matches(line, prompt) { break }
            // Between its two counts, Playwright lists the names of the tests.
            guard matches(line, keyword), passed == nil || !line.contains(" › ") else { continue }
            line = misreadZero.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "0")
            let failed = max(
                statement(of: breakdown, in: line, unless: [isCode, pastFailure]) ?? -1, statement(of: failure, in: line, unless: [noFailure, pastFailure]) ?? -1
            )
            if failed > statement(of: everything, in: line, unless: [noSuccess]) ?? -1 {
                guard let passed else { return .debugging }
                return summaries.contains { matches(passed, $0.end) && matches(line, $0.failed) } ? .debugging : .success
            }
            guard statement(of: success, in: line, unless: [noSuccess]) != nil else {
                // It may be older or newer than the results above it.
                if passed == nil, statement(of: failure, in: line, unless: [noFailure]) != nil
                    || statement(of: breakdown, in: line, unless: [isCode]) != nil { return nil }
                continue
            }
            if passed != nil, matches(line, project) { continue }
            guard passed == nil, summaries.contains(where: { matches(line, $0.end) }) else { return .success }
            passed = line
        }
        return passed == nil ? nil : .success
    }

    /// Some tools print several results, and the good one last.
    private static let summaries = [
        // Playwright starts with "1 failed" and its names.
        (
            end: regex("\(start)[0-9]+ passed(?: ?\\([0-9.]+(?:ms|[smh])\\))?\(end)"),
            failed: regex("\(start)[0-9]+ (?:failed\(end)|errors? w(?:as|ere) not a part of)")
        ),
        // Jest and Vitest count the files, some of which may not even load, in the line above.
        (end: regex("\(start)Tests\\b"), failed: regex("\(start)Test (?:Suites|Files)\\b")),
        // Swift has two kinds of tests. Go and .NET have one result for each project.
        (end: regex("\\bTest run with [0-9]+ tests?\\b"), failed: regex("\\bExecuted [0-9]+ tests?, with\\b")),
        (end: project, failed: regex("\(start)(?:Failed! |FAIL\\s+\\S)"))
    ]
    private static let project = regex("\(start)(?:Passed! |ok\\s+\\S+\\s)")
    /// What is above belongs to another command.
    private static let prompt = regex("(?<![0-9])[%$❯➜](?:\\s|$)")

    /// The recognizer for Chinese gives English text full-width signs, too, and reads "erTOrS"
    /// and "falled" in small letters.
    private static func corrected(_ text: String) -> String {
        let halfWidth = String(String.UnicodeScalarView(text.unicodeScalars.map { sign in
            (0xFF01...0xFF5E).contains(sign.value) ? Unicode.Scalar(sign.value - 0xFEE0)! : sign
        }))
        return misreadWords.reduce(halfWidth) { text, misread in
            misread.word.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: misread.meaning)
        }
    }
    private static let misreadWords = [
        (word: regex("\\b(?!error)e[ritl]{2}[o0][ril](?=s?\\b)", .caseInsensitive), meaning: "error"),
        (word: regex("\\b(?!fail)fa[il1]{2}(?=(?:ed|ures?)\\b)", .caseInsensitive), meaning: "fail")
    ]

    /// Vision takes a slashed zero for one of these signs as well, or for two in a row. They
    /// only mean zero next to a tool's words, or where something is counted in Chinese: at the
    /// start of a sentence, "•" begins a list.
    private static let misreadZero: NSRegularExpression = {
        let sign = "[obdpqe@ø•①②]", count = "(?-i:(?:tests? |checks? )?(?:fail(?:ed|ures?|ing)?|errors?(?:\\(s\\))?)(?!\\w))"
        let first = "(?<=^[^\\w\\t]{0,20}|\\t[^\\w\\t]{0,20})"
        return regex([
            "(?<=[,;(|] {0,8}|\\bwith )\(sign)(?: [)|il])?(?= \(count))", "(?<![0-9.])0 [)|il](?= \(count))",
            "(?<=\\bfail {1,4}|\\b(?:failed|failures|errors)(?::[ \\t]{0,8}| ))\(sign)(?=\\s*(?:$|[\\t,;|]))",
            "\(first)\(sign)(?= \(count), (?:[0-9]|\(sign) ))", "\(first)[o@ø②](?= \(count)\\s*(?:$|[\\t,;)\\]]))",
            "(?<=\\[ {0,20}|^)•(?= (?-i:tests failed)\\s*(?:$|\\]))", "(?<![a-z0-9])[@ø◎①②⑧oq](?= ?(?:个|条|项(?!目)))",
            "(?<=(?:失败|错误): ?)[@ø◎①②⑧oqu](?=\\s|$)"
        ].joined(separator: "|"), .caseInsensitive)
    }()

    /// Whether a line of a window is worth a second look, because its numbers matter. Behind
    /// a Chinese comma, a slashed zero may become the first letter of the next word.
    static func countsFailures(_ line: String) -> Bool { matches(corrected(line), counts) }
    private static let counts = regex("\\b[oq]?(?:fail|failed|failures?|failing|errors)\\b", .caseInsensitive)

    private static func matches(_ line: String, _ pattern: NSRegularExpression) -> Bool {
        pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    /// Where the line last names a result that nothing around it takes back.
    private static func statement(of result: NSRegularExpression, in line: String, unless excuses: [NSRegularExpression]) -> Int? {
        // One long line can name the same result a thousand times. Marking it on a
        // mutable copy keeps that from rebuilding the whole line for every match.
        let original = line as NSString
        let marked = NSMutableString(string: line)
        return result.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed().first { match in
            let found = original.substring(with: match.range)
            let mark = !found.contains(where: \.isNumber) ? "□" : found.contains(":") ? "◆" : "■"
            marked.replaceCharacters(in: match.range, with: mark)
            let start = max(0, match.range.location - 120), end = min(marked.length, match.range.location + 120)
            let excused = excuses.contains { excuse in
                excuse.firstMatch(
                    in: marked as String, options: [.withoutAnchoringBounds, .withTransparentBounds], range: NSRange(location: start, length: end - start)
                ) != nil
            }
            marked.replaceCharacters(in: NSRange(location: match.range.location, length: (mark as NSString).length), with: found)
            return !excused
        }?.range.location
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
