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
            scene = latestResult(in: "\(title)\n\(ocrText.lowercased())") ?? scene
        case .writing where known?.opensEveryDocument == true:
            scene = documents.first { $0.words.last(in: "\(title)\n\(normalized(appName))") != nil }?.scene ?? scene
        case .messaging where meetingWindow.last(in: title) != nil:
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
        (.email, Words("gmail", "- outlook", "qq邮箱", "网易邮箱"),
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
        (.meeting, Words("会议中")),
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

    private static let meetingWindow = Words("飞书会议", "钉钉会议", "会议中", "视频会议")

    private static func page(title: String, appName: String, text: String) -> PetScene? {
        // A page names its site last: "How to write a research paper - YouTube".
        // A site installed as an app has nothing but its own name.
        for candidate in [title, appName] {
            let found = sites.compactMap { site in site.words.last(in: candidate).map { (site.scene, $0) } }
            if let site = found.max(by: { $0.1 < $1.1 }) { return site.0 }
        }
        // The address bar comes before the page, and links further down prove nothing.
        if let host = firstHost(in: text) {
            let found = sites.compactMap { site in
                site.hosts.filter { host == $0 || host.hasSuffix("." + $0) }.map(\.count).max().map { (site.scene, $0) }
            }
            if let site = found.max(by: { $0.1 < $1.1 }) { return site.0 }
        }
        return (documents + topics).first { $0.words.last(in: title) != nil }?.scene
    }

    private static let hostPattern = regex(
        "(?<![a-z0-9@.-])(?:[a-z0-9-]+\\.)+(?:com|cn|org|net|tv|edu|gov|io|co|me|ai|app|dev|info|hk|tw|jp|uk|de|us)(?![a-z0-9-])"
    )

    private static func firstHost(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        return hostPattern.firstMatch(in: text, range: range).flatMap { Range($0.range, in: text) }.map { String(text[$0]) }
    }

    // MARK: - Build and test results

    private static let failure = regex([
        "(?<!\\b0 )(?<!\\bno )\\b(?:build|compilation|tests?|deployment) (?:failed|failure)\\b",
        "\\b[1-9][0-9,]* (?:tests? |checks? )?(?:failed|failures?|failing)\\b",
        ":[0-9]+: (?:fatal )?error:", "\\berror\\[e[0-9]+\\]", "\\berror ts[0-9]+:", "\\bfatal: ",
        "\\bfatal error\\b", "\\bsegmentation fault\\b", "\\btraceback\\b", "\\bexception in thread\\b",
        "\\b(?:uncaught|unhandled) \\w*(?:exception|error)\\b", "\\bpanicked at\\b", "\\bnpm err!",
        "(?:编译|构建|测试|部署|运行)失败", "(?<!没有|不再|不|无|未)报错", "失败[:：]", "未捕获的?异常", "异常[:：]"
    ].joined(separator: "|"))

    private static let success = regex([
        "\\bbuild (?:succeeded|successful|success|complete)\\b", "\\b(?:successfully built|compiled successfully)\\b",
        "\\btests? passed\\b", "\\b[1-9][0-9,]* (?:tests? )?(?:passed|passing)\\b",
        "\\b0 (?:tests? |checks? )?(?:failed|failures?|failing)\\b",
        "(?:编译|构建|部署)成功", "测试(?:全部)?通过"
    ].joined(separator: "|"))

    /// The lowest line is the newest. Within a line a failure wins, because test
    /// runners print "1 failed, 5 passed".
    private static func latestResult(in text: String) -> PetScene? {
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            let line = String(line)
            let range = NSRange(line.startIndex..., in: line)
            if failure.firstMatch(in: line, range: range) != nil { return .debugging }
            if success.firstMatch(in: line, range: range) != nil { return .success }
        }
        return nil
    }

    // MARK: - Words

    /// Places that contain a keyword by accident: 南京东路 and 北京东站 are not the shop
    /// 京东, and 国家会议中心 is not a meeting.
    private static let lookalikes = regex("[南北东]京东|会议中心")

    private static func withoutLookalikes(_ text: String) -> String {
        lookalikes.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants, and the tests build every one of them.
        try! NSRegularExpression(pattern: pattern)
    }

    /// Finds whole words: "arxiv" but not "marxivism". Chinese has no spaces, so
    /// only ASCII letters and digits count as neighbors.
    private struct Words {
        private let pattern: NSRegularExpression

        init(_ words: String...) {
            func isASCIIWord(_ character: Character?) -> Bool {
                character.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false
            }
            pattern = AwarenessClassifier.regex(words.map { word in
                (isASCIIWord(word.first) ? "(?<![a-z0-9])" : "")
                    + NSRegularExpression.escapedPattern(for: word)
                    + (isASCIIWord(word.last) ? "(?![a-z0-9])" : "")
            }.joined(separator: "|"))
        }

        /// Where the last match ends.
        func last(in text: String) -> Int? {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).last.map { NSMaxRange($0.range) }
        }
    }
}
