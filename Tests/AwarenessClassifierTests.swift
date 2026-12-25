import Foundation

private struct SceneCase {
    let name: String
    let app: String
    let bundle: String
    let title: String
    let text: String
    let idle: TimeInterval
    let active: TimeInterval
    let hour: Int
    let expected: PetScene
}

enum AwarenessClassifierTests {
    static func run() {
        let cases: [SceneCase] = [
            SceneCase(name: "coding", app: "Codex", bundle: "com.openai.codex", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .coding),
            SceneCase(name: "claude coding", app: "Claude", bundle: "com.anthropic.claudefordesktop", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .coding),
            SceneCase(name: "debugging", app: "Xcode", bundle: "com.apple.dt.Xcode", title: "", text: "Build Failed fatal error", idle: 1, active: 30, hour: 14, expected: .debugging),
            SceneCase(name: "success", app: "Terminal", bundle: "com.apple.Terminal", title: "", text: "All tests passed 0 failures", idle: 1, active: 30, hour: 14, expected: .success),
            SceneCase(name: "spreadsheet", app: "Microsoft Excel", bundle: "com.microsoft.Excel", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .spreadsheet),
            SceneCase(name: "long work", app: "Microsoft Excel", bundle: "com.microsoft.Excel", title: "", text: "", idle: 1, active: 3_100, hour: 14, expected: .jailWork),
            SceneCase(name: "finance", app: "Bloomberg", bundle: "com.bloomberg", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .finance),
            SceneCase(name: "writing", app: "Microsoft Word", bundle: "com.microsoft.Word", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .writing),
            SceneCase(name: "reading", app: "Preview", bundle: "com.apple.Preview", title: "paper.pdf", text: "", idle: 1, active: 30, hour: 14, expected: .reading),
            SceneCase(name: "research", app: "Google Chrome", bundle: "com.google.Chrome", title: "Google Scholar", text: "research paper", idle: 1, active: 30, hour: 14, expected: .research),
            SceneCase(name: "meeting", app: "zoom.us", bundle: "us.zoom.xos", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .meeting),
            SceneCase(name: "messaging", app: "Slack", bundle: "com.tinyspeck.slackmacgap", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .messaging),
            SceneCase(name: "email", app: "Mail", bundle: "com.apple.mail", title: "Inbox", text: "", idle: 1, active: 30, hour: 14, expected: .email),
            SceneCase(name: "design", app: "Figma", bundle: "com.figma.Desktop", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .design),
            SceneCase(name: "video", app: "Google Chrome", bundle: "com.google.Chrome", title: "YouTube", text: "", idle: 1, active: 30, hour: 14, expected: .entertainment),
            SceneCase(name: "music", app: "Spotify", bundle: "com.spotify.client", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .music),
            SceneCase(name: "gaming", app: "Steam", bundle: "com.valvesoftware.steam", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .gaming),
            SceneCase(name: "shopping", app: "Safari", bundle: "com.apple.Safari", title: "淘宝", text: "购物车", idle: 1, active: 30, hour: 14, expected: .shopping),
            SceneCase(name: "browser", app: "Safari", bundle: "com.apple.Safari", title: "Example", text: "", idle: 1, active: 30, hour: 14, expected: .browsing),
            SceneCase(name: "break", app: "Finder", bundle: "com.apple.finder", title: "", text: "", idle: 1, active: 30, hour: 14, expected: .breakTime),
            SceneCase(name: "away priority", app: "Codex", bundle: "com.openai.codex", title: "", text: "", idle: 301, active: 30, hour: 14, expected: .away),
            SceneCase(name: "late coding stays coding", app: "Codex", bundle: "com.openai.codex", title: "", text: "", idle: 1, active: 30, hour: 23, expected: .coding),
            SceneCase(name: "late generic", app: "Finder", bundle: "com.apple.finder", title: "", text: "", idle: 1, active: 30, hour: 23, expected: .lateNight)
        ]

        expectEqual(PetScene.allCases.count, 23, "scene count")
        for item in cases {
            let result = AwarenessClassifier.classify(
                appName: item.app,
                bundleIdentifier: item.bundle,
                windowTitle: item.title,
                ocrText: item.text,
                idleSeconds: item.idle,
                activeDuration: item.active,
                hour: item.hour
            )
            expectEqual(result, item.expected, item.name)
        }
        appsByIdentifierAndName()
        pagesInABrowser()
        buildResults()
        officeSuites()
        idleAndNight()
        nothingMoreThanNeeded()
    }

    /// PRIVACY.md and MANUAL.md say which windows are read. This is that list.
    private static func nothingMoreThanNeeded() {
        let apps: [(name: String, bundle: String, isWork: Bool, evidence: WindowEvidence?)] = [
            ("终端", "com.apple.Terminal", true, .text), ("Claude", "com.anthropic.claudefordesktop", true, .text),
            ("Safari浏览器", "com.apple.Safari", false, .addressBar), ("Google Chrome", "com.google.Chrome", false, .addressBar),
            ("微信", "com.tencent.xinWeChat", false, .title), ("WPS Office", "", true, .title),
            ("Banking", "com.example.bank", false, .title), ("Microsoft Excel", "com.microsoft.Excel", true, nil),
            ("Microsoft Word", "com.microsoft.Word", true, nil), ("备忘录", "com.apple.Notes", true, nil),
            ("邮件", "com.apple.mail", false, nil), ("预览", "com.apple.Preview", false, nil),
            ("音乐", "com.apple.Music", false, nil), ("Zoom", "us.zoom.xos", false, nil)
        ]
        for app in apps {
            let profile = AwarenessClassifier.profile(appName: app.name, bundleIdentifier: app.bundle)
            expectEqual(profile.evidence, app.evidence, "\(app.name): what is read")
            expectEqual(profile.isWork, app.isWork, "\(app.name): work or not")
        }
    }

    private static func scene(
        _ app: String, _ bundle: String = "", title: String = "", text: String = "",
        idle: TimeInterval = 1, active: TimeInterval = 30, hour: Int = 14
    ) -> PetScene {
        AwarenessClassifier.classify(
            appName: app, bundleIdentifier: bundle, windowTitle: title, ocrText: text,
            idleSeconds: idle, activeDuration: active, hour: hour
        )
    }

    private static func appsByIdentifierAndName() {
        // On a Mac in Chinese, the names are Chinese and only the identifier helps.
        let apps: [(name: String, bundle: String, expected: PetScene)] = [
            ("终端", "com.apple.Terminal", .coding), ("音乐", "com.apple.Music", .music),
            ("信息", "com.apple.MobileSMS", .messaging), ("邮件", "com.apple.mail", .email),
            ("日历", "com.apple.iCal", .jailWork), ("提醒事项", "com.apple.reminders", .jailWork),
            ("备忘录", "com.apple.Notes", .writing), ("预览", "com.apple.Preview", .reading),
            ("图书", "com.apple.iBooksX", .reading), ("访达", "com.apple.finder", .breakTime),
            ("系统设置", "com.apple.systempreferences", .breakTime), ("FaceTime通话", "com.apple.FaceTime", .meeting),
            ("Safari浏览器", "com.apple.Safari", .browsing), ("股市", "com.apple.stocks", .finance),
            ("Pages文稿", "com.apple.iWork.Pages", .writing), ("Numbers表格", "com.apple.iWork.Numbers", .spreadsheet),
            ("Keynote讲演", "com.apple.iWork.Keynote", .presentation),
            ("NeteaseMusic", "com.netease.163music", .music), ("QQMusic", "com.tencent.QQMusicMac", .music),
            ("QQ", "com.tencent.qq", .messaging), ("WeChat", "com.tencent.xinWeChat", .messaging),
            ("企业微信", "com.tencent.WeWorkMac", .messaging), ("Lark", "com.electron.lark", .messaging),
            ("DingTalk", "com.alibaba.DingTalkMac", .messaging), ("TencentMeeting", "com.tencent.meeting", .meeting),
            ("Webex", "Cisco-Systems.Spark", .meeting), ("Microsoft Teams", "com.microsoft.teams2", .meeting),
            ("同花顺iFinD", "cn.com.10jqka.iFinDmac", .finance), ("Code", "com.microsoft.VSCode", .coding),
            ("PyCharm", "com.jetbrains.pycharm", .coding), ("GoLand", "com.jetbrains.goland", .coding),
            ("Cursor", "com.todesktop.230313mzl4w4u92", .coding), ("Warp", "dev.warp.Warp-Stable", .coding),
            ("Zoom", "us.zoom.xos", .meeting), ("Zoom Workplace", "", .meeting),
            ("Safari Technology Preview", "com.apple.SafariTechnologyPreview", .browsing),
            ("LibreOffice Calc", "org.libreoffice.script", .spreadsheet), ("WPS Office", "", .writing),
            ("World of Warcraft", "com.blizzard.worldofwarcraft", .gaming),
            ("Ghostty", "com.mitchellh.ghostty", .coding), ("Arc", "company.thebrowser.Browser", .browsing),
            ("Brave Browser", "com.brave.Browser", .browsing), ("\u{200E}WhatsApp", "net.whatsapp.WhatsApp", .messaging),
            ("IINA", "com.colliderli.iina", .entertainment), ("Notion Calendar", "com.cron.electron", .jailWork),
            // Names alone, for apps whose identifier is not listed.
            ("微信", "", .messaging), ("微信读书", "", .reading), ("微信开发者工具", "", .coding), ("LINE", "", .messaging),
            ("\u{200E}WhatsApp", "", .messaging), ("Adobe Photoshop 2026", "", .design), ("网易云音乐", "", .music),
            ("Visual Studio Code - Insiders", "", .coding), ("Google Chrome Beta", "", .browsing), ("桌面", "", .companion),
            // A piece of a name proves nothing.
            ("Install Command Line Developer Tools", "com.example.installer", .companion),
            ("Search", "com.example.search", .companion), ("Email Archiver", "com.example.archiver", .companion),
            ("Linear", "com.linear", .companion),
            ("Bookshelf Designer", "com.example.shelf", .companion), ("Sparkle Updater", "com.example.update", .companion),
            ("Everything", "com.example.everything", .companion), ("Windows App", "com.example.remote", .companion)
        ]
        for app in apps {
            expectEqual(scene(app.name, app.bundle), app.expected, "\(app.name) \(app.bundle)")
        }
        // What an app shows does not change what it is.
        let excel = "com.microsoft.Excel"
        expectEqual(scene("Microsoft Excel", excel, title: "portfolio.xlsx", text: "Meeting 行情"), .spreadsheet, "words in a sheet")
        expectEqual(scene("邮件", "com.apple.mail", text: "Team meeting at 3 论文 购物车"), .email, "words in a mail")
        expectEqual(scene("Slack", "com.tinyspeck.slackmacgap", text: "meeting notes youtube.com"), .messaging, "words in a chat")
        expectEqual(scene("Codex", "com.openai.codex", text: "Schedule a meeting about 行情"), .coding, "words in a prompt")
        expectEqual(scene("飞书", "com.electron.lark", title: "飞书会议"), .meeting, "a call inside a chat app")
    }

    private static func pagesInABrowser() {
        let chrome = "com.google.Chrome"
        let titles: [(title: String, expected: PetScene)] = [
            ("How to write a research paper - YouTube", .entertainment), ("晚安歌单 - YouTube Music", .music),
            ("【4K】论文答辩现场_哔哩哔哩_bilibili", .entertainment), ("收件箱 (3) - name@example.com - Gmail", .email),
            ("Mail - Name - Outlook", .email), ("2027 Global Market Outlook", .browsing),
            ("Amazon.com: Desk Lamp", .shopping), ("Amazon rainforest - Wikipedia", .browsing),
            ("商品名-淘宝网", .shopping), ("Attention Is All You Need | Semantic Scholar", .research),
            ("贵州茅台(600519)股票价格_行情_走势图—东方财富网", .finance), ("Budget - Google Sheets", .spreadsheet),
            ("Pitch - Google Slides", .presentation), ("Notes - Google Docs", .writing), ("1706.03762.pdf", .reading),
            ("Team meeting tips", .browsing), ("My portfolio", .browsing), ("Marxivism", .browsing),
            ("【台灯】行情 报价 价格 评测-京东", .shopping), ("南京东路步行街_百度百科", .browsing),
            ("北京东站到天津", .browsing), ("国家会议中心 - 官网", .browsing), ("会议中 - 产品周会", .meeting),
            ("github.com/example/pet", .browsing), ("", .browsing)
        ]
        for page in titles {
            expectEqual(scene("Google Chrome", chrome, title: page.title), page.expected, page.title)
        }
        let texts: [(text: String, expected: PetScene)] = [
            ("[1706.03762] Attention\narxiv.org/abs/1706.03762\nAbstract", .research),
            ("Video\nhttps://www.youtube.com/watch?v=1", .entertainment), ("Songs\nmusic.youtube.com/playlist", .music),
            // Bookmarks, links, and page text are not where the person is.
            ("Repo\ngithub.com/example/pet\nYouTube 淘宝 Gmail\nWatch the demo: youtube.com/watch?v=1", .browsing),
            ("name@gmail.com\nexample.com\n购物车", .browsing)
        ]
        for page in texts {
            expectEqual(scene("Google Chrome", chrome, title: "Page", text: page.text), page.expected, page.text)
        }
        expectEqual(scene("YouTube", "com.google.Chrome.app.agimnkijcaahngcdmfeangaknmldooml"), .entertainment, "a site as an app")
        expectEqual(scene("Unknown Player", "com.example.player", title: "bilibili"), .entertainment, "an unknown app's title")
    }

    private static func buildResults() {
        let results: [(text: String, expected: PetScene)] = [
            ("Executed 24 tests, with 0 failures (0 unexpected)", .success), ("Total: 293 checks, 0 failed", .success),
            ("0 tests failed", .success), ("test result: ok. 5 passed; 0 failed; 0 ignored", .success),
            ("Build complete! (0.12s)", .success), ("BUILD SUCCESSFUL in 3s", .success), ("** BUILD SUCCEEDED **", .success),
            ("Executed 24 tests, with 10 failures", .debugging), ("Tests  1 failed | 5 passed (6)", .debugging),
            ("=== 2 failed, 40 passed in 1.20s ===", .debugging), ("main.swift:12:5: error: cannot find 'x' in scope", .debugging),
            ("error[E0425]: cannot find value", .debugging), ("Traceback (most recent call last):", .debugging),
            ("thread 'main' panicked at src/main.rs", .debugging), ("Uncaught TypeError: x is not a function", .debugging),
            ("测试失败：3 个", .debugging), ("这里又报错了", .debugging), ("测试全部通过", .success),
            // The newest line decides.
            ("Build failed\n$ make\nBuild succeeded", .success), ("All tests passed\n$ make\nBuild failed", .debugging),
            // Source code and ordinary words are not results.
            ("func load(error: Error) { completion(error: nil) }", .coding), ("// 异常处理 no tests failed", .coding),
            ("没有报错", .coding), ("fatalError(message)", .coding), ("0 warnings", .coding), ("", .coding)
        ]
        for result in results {
            expectEqual(scene("Terminal", "com.apple.Terminal", text: result.text), result.expected, result.text)
        }
        expectEqual(scene("Safari", "com.apple.Safari", text: "Build failed"), .browsing, "results only count in coding apps")
        expectEqual(scene("Terminal", "com.apple.Terminal", text: "Build failed", active: 9_000), .debugging, "a result beats long work")
    }

    private static func officeSuites() {
        for (title, expected) in [
            ("预算.xlsx", PetScene.spreadsheet), ("数据.csv - WPS Office", .spreadsheet), ("汇报.pptx", .presentation),
            ("合同.docx", .writing), ("论文.pdf", .reading), ("", .writing)
        ] {
            expectEqual(scene("WPS Office", "com.kingsoft.wpsoffice.mac", title: title), expected, "WPS \(title)")
        }
        expectEqual(scene("LibreOffice", "org.libreoffice.script", title: "Untitled 1 - LibreOffice Calc"), .spreadsheet, "Calc")
        expectEqual(scene("Microsoft Word", "com.microsoft.Word", title: "table.xlsx notes"), .writing, "Word opens documents only")
    }

    private static func idleAndNight() {
        let chrome = "com.google.Chrome"
        expectEqual(scene("zoom.us", "us.zoom.xos", idle: 900), .meeting, "listening is not leaving")
        expectEqual(scene("zoom.us", "us.zoom.xos", idle: 1_800), .away, "nobody is in the meeting any more")
        expectEqual(scene("Google Chrome", chrome, title: "Film - YouTube", idle: 900), .entertainment, "watching is not leaving")
        expectEqual(scene("Google Chrome", chrome, title: "News", idle: 300), .away, "an idle page")
        expectEqual(scene("Google Chrome", chrome, title: "News", hour: 2), .lateNight, "browsing at night")
        expectEqual(scene("日历", "com.apple.iCal", hour: 23), .lateNight, "planning at night")
        expectEqual(scene("Google Chrome", chrome, title: "Film - YouTube", hour: 2), .entertainment, "a video at night")
        expectEqual(scene("Unknown", "com.example.unknown", hour: 5), .lateNight, "an unknown app at night")
        expectEqual(scene("Unknown", "com.example.unknown", hour: 6), .companion, "the morning")
        expectEqual(scene("Xcode", "com.apple.dt.Xcode", active: 4_500, hour: 23), .jailWork, "long work at night")
        expectEqual(scene("Google Chrome", chrome, title: "Notes - Google Docs", active: 9_000), .writing, "a tab is not a shift")
    }
}
