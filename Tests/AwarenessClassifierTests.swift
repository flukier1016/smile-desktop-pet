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
        for title in ["飞书会议", "会议中 - 产品周会", "视频会议"] {
            expectEqual(scene("飞书", "com.electron.lark", title: title), .meeting, "a call inside a chat app: \(title)")
        }
        for title in ["公司视频会议通知群", "视频会议设备采购群", "会议纪要 - 飞书云文档", "#zoom-meetings"] {
            expectEqual(scene("微信", "com.tencent.xinWeChat", title: title), .messaging, "a chat about calls: \(title)")
        }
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
            ("国务院常务会议中的三个信号", .browsing), ("China Economy - Outlook and Risks", .browsing),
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
            ("name@gmail.com\nexample.com\n购物车", .browsing),
            // The titles of other tabs stand beside the title of this one. A tab in the text
            // separates what is far apart in the window.
            ("Attention Is All You Need\tAmazon.com: LED Desk Lamp\n🔒 arxiv.org/abs/1706.03762 ☆\nGitHub\tDocs", .research),
            ("Attention Is All You Need Amazon.com: LED Desk Lamp\narxiv.org\nyoutube.com", .research),
            ("Amazon.com. Spend less.\tPull requests\ngithub.com/example/pet/pulls", .browsing),
            ("Hacker News\t京东(JD.COM)-正品低价\nnews.ycombinator.com\nGitHub", .browsing),
            ("Amazon.com\tarXiv\n← → C arxiv.org/abs/1706.03762", .research),
            ("http://localhost:8080/youtube.com\nPage", .browsing), ("https://www.bilibili.com", .entertainment)
        ]
        for page in texts {
            expectEqual(scene("Google Chrome", chrome, title: "Page", text: page.text), page.expected, page.text)
        }
        expectEqual(scene("YouTube", "com.google.Chrome.app.agimnkijcaahngcdmfeangaknmldooml"), .entertainment, "a site as an app")
        expectEqual(scene("Unknown Player", "com.example.player", title: "bilibili"), .entertainment, "an unknown app's title")
    }

    private static let failures = [
        "FAILED: CMakeFiles/pet.dir/main.cpp.o", "[  FAILED  ] Pet.Layers (0 ms)", "//pet:layers_test    FAILED in 0.3s", "test tests::layers ... FAILED",
        "> Task :compileJava FAILED", "FAILED tests/test_pet.py::test_layers - AssertionError: assert 1 == 2", "** ARCHIVE FAILED **",
        "error: linking with `cc` failed: exit status: 1", "error Command failed with exit code 1.", "clang: error: linker command failed with exit code 1",
        "pet.c:12:3: error: expected ';' before '}' token", "pet.cpp(12): error C2065: 'x': undeclared identifier", "pet.fs(3,5): error FS0039: The value 'x' is not defined.",
        "src/view.ts:12:5 - error TS2304: Cannot find name 'x'.", "error during build:", "PHP Fatal error:  Allowed memory size exhausted", "Segmentation fault: 11",
        "Exception in thread \"main\" java.lang.NullPointerException", "panic: runtime error: index out of range [3] with length 3", "Process finished with exit code 1",
        "/usr/bin/python3: No module named pet", "[ERROR] Failed to execute goal compile: Compilation failure", "Test Failed",
        "致命错误：找不到 pet.h", "未捕获的异常：索引越界", "发生异常：索引越界", "成功：9，失败：1",
        "Failed to compile.", "ERROR in ./src/pet.js", "src\tFAIL example.com/pet", "5 passed, 1 skipped, 2 failed", "96% tests passed, 9 tests failed out of 124",
        // A list begins with a sign that looks like a zero.
        "• Tests failed on CI", "• Build failed: missing module", "• 构建失败：缺少依赖", "• Deployment failed", "o Build failed", "② Tests failed on CI", "Open: • Build failed",
        // "Not" and "fixed" belong to something else here.
        "未找到模块导致编译失败", "依赖未安装导致构建失败。", "无法连接服务器导致部署失败", "网络不通导致安装失败", "因为没有权限部署失败", "由于没有安装依赖构建失败",
        "安装失败：0x80070005", "部署失败：05:12:33 超时", "构建失败：0.5s 后退出", "测试失败： 06 9нн",
        "解决冲突后编译失败", "没想到报错了", "若干测试失败", "修改后仍有 2 个测试失败", "2 个测试失败，待修复", "还有 2 个错误需要修复", "当前构建失败",
        // Zero belongs to the count next to it.
        "5 runs, 5 assertions, 0 failures, 1 errors, 0 skips", "0 examples, 0 failures, 1 error occurred outside of examples", "24 passed, 0 failed, 2 errors",
        "Passed: 0 | Failed: 1 | Skipped: 0", "Total: 5 Passed: 4 Skipped: 0 Failed: 1", "Errors: 0 Failures: 2", "通过：0 失败：2", "1 failed, 5 passed,",
        "I'm sorry, the build failed again.", "I've run the suite: 2 tests failed.", "// load the picture\tBuild failed", "echo hi\tBuild failed",
        "Build completed with errors", "Build completed unsuccessfully in 0:01:23", "构建完成，但有错误", "之前好好的现在构建失败了", "原来是构建失败了",
        "构建失败 请修复后重试", "2 个测试失败正在修复", "2 个测试失败还没有修好", "因为没有权限部署失败了",
        "2 of 24 tests failed", "1 of 1 failed (100%)", "0 skipped 1 failed", "0 Warning(s) 2 Error(s)", "no warnings, 2 errors", "There were 2 errors:", "Fail:               1",
        "5 successes / 0 failures / 1 error / 0 pending", "Build finished with exit code 1", "警告 0 错误 2", "✓ 4 passed ✗ 1 failed", "怎么又构建失败了",
        "检查完成：2 erTOrS", "== 1 eITOr in 0.12s ===", "erTOr TS2304： Cannot find name'x'.", "FAILED | 4 passed | 1 falled (1 12ms ）", "[ERROR] Tests run: 5, Fallures: 2, Errors: 0",
        "error［E@425］：cannot find value ‘x'in this scope", "error［E04251: cannot find value x' in this scope", "npm ERR: code ELTFECYCLE",
        "pet.cpp（12）：error C2065：'x'： undeclared identifier", "pet. fs（3, 5）：error FS0039: The value'x' is not defined.", "error ［E0425］：cannot find value",
        "panic:runtime error: index out of range ［3］ with length 3", "ERROR in•/src/pet.js", "ERROR in./src/pet.js", "test tests::layers •.. FAILED",
        "clang: error: linker command failed with e) exit code 1", "error Command failed with exit code ] 1.", "make： *** ［alLJ Error 1", "make： *** Lall」 Error 1", "FAILexample.com/pet/view 0.300s", "[build] 2 errors, 1 warning", "L FAILED 1 Pet.Layers (0 ms)", "• FAILED ］ Pet.Layers （0 ms）", "| FAILED | 1 test, listed below:", "［ FAILED 1 1 test, listed below：",
        // The recognizer for Chinese prints signs in full width.
        "error：could not compile 'pet' due to 2 previous errors", "fatal：not a git repository （or any of the parent directories）：.git",
        "Traceback（most recent call last）：", "make： *** ［all］ Error 1", "✖ 5 problems （2 errors， 3 warnings）",
        "20261225 10:12:33 build failed", "After the fix: 2 tests failed", "fix.test.js: 2 tests failed", "Fixing lint... 2 tests failed",
        "The build failed again after I fixed the import.", "The build failed — want me to fix it?", "The build failed - want me to fix it?",
        "Found 5 errors (3 fixed, 2 remaining).", "commit a1b2c3d broke it: 2 tests failed", "Error message: the build failed",
        "2 tests failed. Let me fix that so all tests pass.", "2 tests failed. Let me fix them and make sure all tests pass.",
        "3 tests failed. I'll keep fixing until all tests pass.", "2 个测试失败，修复后测试通过再提交", "2 个测试失败，后面我会让测试全部通过。",
        "2 个测试失败，还没全部修复", "2 tests failed and are not fixed yet", "构建失败了，", "✅ 23 passed, 1 failed", "通过 5 失败 1",
        "2 tests are still failing.", "The build is still failing.", "The build still fails.", "2 tests have failed.", "2 个测试仍然失败", "构建还是失败",
        "这次构建又失败了", "测试仍有失败", "编译不通过", "构建没有成功", "2 个测试挂了，我来看看。", "CI 又挂了", "构建失败了 需要我修复吗？",
        "The build failed even though I fixed the import.", "All 24 tests pass now, but the build is still failing.",
        "tests/test_pet.py::test_layers FAILED                  [ 50%]", "Executed 3 out of 5 tests: 3 tests pass, 1 fails to build and 1 was skipped.",
        "Executed 5 out of 5 tests: 4 tests pass and 1 fails locally.", "4 tests pass and 1 fails 1ocally.", "Executed 2 out of 2 tests: 2 fail locally.",
        "I ran it without the flag and the build failed", "I fixed the import. The build failed again.", "After 3 minutes the build failed", "Ran `npm test`: 2 tests failed",
        "All checks have failed", "All checks failed", "The terminal process terminated with exit code: 1"
    ]
    private static let successes = [
        "通过: 24 失败: 0 跳过: 0", "通过 5 失败 0", "测试全部通过，", "构建成功，", "All tests still pass.", "功能测试和性能测试都通过了", "应用构建成功",
        "主要测试全部通过", "[x] All tests pass", "-LX」All tests pass", "构建完成 100%", "构建完成，耗时 3 秒", "测试通过，开始部署", "Executed 5 out of 5 tests: 5 tests pass.",
        "I made sure all 24 tests pass.", "Build and tests passed on the first try.", "The build now succeeds.", "The tests pass now.",
        "Build complete - 3.2s", "Build success ✓", "构建终于成功了", "测试终于全部通过了", "检查全部通过", "构建成功——要部署吗？", "测试全部通过了 要提交吗？",
        "I've run the suite: all 24 tests passed.", "After the fix all 24 tests pass.", "When I ran it again all 24 tests passed.", "No code was changed and all 24 tests pass",
        "0 tests failed", "ø tests failed", "[         ø tests failed          ]", "[         • tests failed          ]", "• tests failed", "O failures", "• errors, o warnings", "• failed, 24 p passed", "0 errOIS， 0 warnings", "② ETTOr（s）",
        "［ PASSED 5 tests.", "［ PASSED J 5 tests.", "［ PASSED\t］ 5 tests.", "◎个错误", "② 个错误", "共12项，②项失败", "共12项，Q项失败", "测试失败：② 个",
        "通过12个，失败②个", "100% tests passed, b) tests failed out o\t5", "oK\texample.com/pet0.012s", "Finisheddev profile ［unoptimized + debuginfol target （s） in 9.52s",
        "Passed! - Failed:\t①，Passed：\t5，Skipped：\t0， Total：\t5", "# FAIL:  0", "[ FAIL 0 | WARN 0 | SKIP 0 | PASS 5 ]", "24 个测试通过，0 个测试失败",
        "0 of 24 tests failed", "None of the 24 tests failed", "24/24 tests passed", "PASSED: 5 FAILED: 0", "Passed 5 Failed 0", "Build finished with exit code 0",
        "All checks have passed", "All tests are passing", "All tests pass", "编译通过了",
        "2 tests failed because of the time zone; all 24 tests pass now.", "构建失败是因为缺少依赖，补上之后测试全部通过。",
        "构建成功后已推送", "Build completed in 3.2s", "Build completed with 3 warnings", "4 passed （1.2m）",
        "修复了 2 个失败的测试，现在 24 个测试全部通过。", "不影响旧代码，测试全部通过", "共 24 个用例，全部通过", "构建成功", "构建完成", "已成功生成。", "I fixed the import, and now all 24 tests pass.",
        "No regressions: all 24 tests pass", "All tests passed!", "All checks passed!", "Test Succeeded", "Test Run Successful.", "Compiled successfully!",
        "Successfully built pet-1.0.tar.gz", "** ARCHIVE SUCCEEDED **", "✓ built in 1.20s", "INFO: Build completed successfully, 5 total actions", "[  PASSED  ] 5 tests.",
        "ok  \tpet\t0.012s", "Finished `dev` profile [unoptimized + debuginfo] target(s) in 0.52s", "ok | 5 passed | ø failed (12ms)", "Failed o, Errors o, Passed 5",
        "Process finished with exit code 0", "Process completed with exit code 0", "The terminal process terminated with exit code: 0",
        "All tests passed on CI", "Tests passed successfully", "All tests passed locally"
    ]
    private static let noResults = [
        "• Errors are logged to stderr", "• Failures are retried", "Failures: b and c",
        // The title of a commit.
        "35572e7 fix: build failed without Xcode", "* 4aefd8b (HEAD -> main, origin/main) test: tests failed in other time zones",
        "[main 02ce31a] fix(ci): tests failed on macOS 14", "HEAD is now at 02ce31a feat: say that all 24 tests passed",
        "    fix: the build failed on macOS 14", "Fixed: 2 tests failed", "修复：构建失败", "fix(网络): 2 个测试失败",
        "0 tests passed", "Test run with 0 tests passed after 0.001 seconds.", "Waiting for build completed", "Build completed event", "已完成部署文档", "构建完成度 80%",
        "图片生成完成", "构建完成前不要合并", "预计今晚部署完成", "--max-failures 3",
        "3/5 tests passed", "0 of 5 tests passed", "Tests passed: 0", "Build success rate 60%", "wait for build complete", "图片生成成功", "已成功生成报告",
        "There were 3 failed login attempts since the last successful login.", "✓ shows build failed (2 ms)", "« says that the tests failed (1.2ms)", "Y says that the tests failed (12 ms)", "ok 1 - says that 2 tests failed",
        // Not yet, not all, or not for sure.
        "并不是所有测试都通过了。", "不是所有测试都通过。", "没有让所有测试通过。", "只有部分测试通过", "目标：测试全部通过", "争取让测试全部通过",
        "I haven't verified that all tests pass.", "I'm not sure that all tests pass.", "I'm not sure all 24 tests passed.",
        "Next I'll fix the import so all tests pass.", "- [ ] All tests pass", "All tests pass locally but fail in CI.",
        "I still can't get all tests passing.", "Almost all tests pass, 3 still fail.", "None of the tests passed.", "3 / 5 tests passed",
        "正在等待 GitHub Actions 构建完成。", "等待 Vercel 部署完成", "构建完成 60%", "构建完成，正在跑测试……", "Build completed, running tests...",
        "构建成功，但首页打不开", "把构建成功的包传上去",
        "Zero tests passed.", "Half of the tests passed.", "Some tests passed, others timed out.", "22/24 个测试通过。", "并非所有测试都通过。",
        "Acceptance criteria: all tests pass", "Step 4: all tests pass", "4. All tests pass.", "待办：测试全部通过", "期望：测试全部通过", "怎么构建成功",
        "It claims all tests pass, which is false.", "我以为测试通过了，其实没有", "昨天构建成功了，今天不行。", "构建还没成功", "构建成功/失败",
        "chore: all tests pass", "| 测试通过 | 撒花 |", "    \"\"\"Tests passed.\"\"\"",
        // It is repaired, or it did not happen.
        "The build no longer fails.", "If the build still fails, clean it first.", "Why is the build still failing?", "构建不再失败", "如果 CI 挂了，看日志。",
        "之前 CI 挂了，现在好了。", "测试没有挂", "电话挂了",
        "没有一个测试失败", "不会再次构建失败", "不再误报构建失败", "没有因此构建失败", "不会因为缺少依赖而构建失败", "免得又构建失败", "不代表测试失败",
        "2 个测试失败，已修复", "共发现 2 个错误，已全部修复。", "发现 2 个错误并修复。", "删除了 2 个失败的测试", "Found 2 errors, both fixed.", "The 2 failing tests pass now.",
        "2 个错误都已修复。", "2 个失败的测试已经修好。", "修复了 2 个失败的测试", "之前报错了，现在没事了", "没有出现构建失败", "不会导致构建失败", "避免因为缺少依赖导致构建失败",
        "Found 3 errors and fixed them.", "Fixed 2 failing tests", "All 3 failing tests now pass.", "Previously 2 tests failed; they pass now.",
        // Questions, conditions, plans, and lists.
        "构建失败了吗？", "部署失败怎么办？", "报错了的话，看日志", "每次构建失败都会发通知", "报错、测试通过、表格、会议等 23 种状态", "结果是构建失败、测试失败或异常",
        "包括网络超时、构建失败。", "比如提交代码、测试通过。", "测试通过、表格和会议都认得", "等待所有测试通过",
        "Why the build failed", "Handle the case where the build failed.", "Did all tests pass?", "Have all 24 tests passed?", "Once all 24 tests pass, tag the release",
        "Why did we get fatal error: unexpectedly found nil?", "I see why: error: cannot find 'x' in scope",
        "Make sure all 24 tests pass before you commit", "Wait until all 24 tests pass", "Merge only after all tests passed", "确保 24 个测试全部通过再提交",
        "测试通过后合并", "等测试全部通过再发布", "需要测试全部通过才能合并", "测试通过率 60%", "测试都通过了吗？", "测试还没有全部通过", "尚未部署成功",
        "比如构建失败", "构建失败提醒", "构建失败/部署失败", "Check that all tests passed.", "Goal: all tests passed",
        // Source code and quotations.
        "if (job.status === 'FAILED') {", "return FAILED;", "const STATUS = 'FAILED'", "const counts = { passed: 0, failed: 0 };", "  failed: 0,", "12   errors: 2,",
        "12 errors: list[str] = []", "12 failed += 1", "45 failures.append(line)", "print(\"Build failed\")", "throw new Error(\"Tests failed\")", "  title: '测试全部通过',",
        "echo \"Build succeeded\"", "echo Build failed", "raise ImportError(\"No module named \" + name)", "raise ValueError(f\"{count} tests failed\")", "// All tests passed", "return .debugging // build failed",
        "(\"Executed 24 tests, with 0 failures\", .success),", "日志里写着“构建失败”，其实没事", "日志里写着”构建失败”，其实没事", "return .debugging |/ build failed", "它在看到「构建失败」时抱头",
        "/// Build failed", "<!-- Build failed -->", "#define FAILED 1", "<string>Build failed</string>", "  - name: Notify build failed", "标题：构建失败", "The log says \"Build failed\" now and then"
    ]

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
            // Many tools print every count, the zeros too.
            ("[INFO] Tests run: 5, Failures: 0, Errors: 0, Skipped: 0, Time elapsed: 0.05 s -- in AppTest", .success),
            ("[ERROR] Tests run: 5, Failures: 2, Errors: 0, Skipped: 0", .debugging),
            ("[ERROR] Tests run: 5, Failures: 0, Errors: 1, Skipped: 0", .debugging), ("[INFO] BUILD FAILURE", .debugging),
            ("[info] Passed: Total 5, Failed 0, Errors 0, Passed 5", .success),
            ("[error] Failed: Total 5, Failed 1, Errors 0, Passed 4", .debugging),
            ("Test Count: 5, Passed: 5, Failed: 0, Warnings: 0, Inconclusive: 0", .success),
            ("Test summary: total: 5, failed: 0, succeeded: 5, skipped: 0", .success),
            ("Passed!  - Failed:     0, Passed:     5, Skipped:     0, Total:     5", .success),
            ("Failed!  - Failed:     1, Passed:     4, Skipped:     0, Total:     5", .debugging),
            ("=== 3 passed, 2 errors in 0.50s ===", .debugging), ("=== 1 error in 0.12s ===", .debugging),
            ("=== 1,204 passed in 9.10s ===", .success), ("5 problems (2 errors, 3 warnings)", .debugging),
            ("Found 0 errors. Watching for file changes.", .success), ("1 warning and 2 errors generated.", .debugging),
            ("** TEST SUCCEEDED **", .success), ("ℹ fail 0", .success), ("ℹ fail 2", .debugging), ("OK (5 tests, 9 assertions)", .success), ("Ran 5 tests in 0.001s", .success),
            ("ok  \texample.com/pet/view\t0.012s", .success), ("FAIL\texample.com/pet/view\t0.300s", .debugging),
            ("--- FAIL: TestLayers (0.00s)", .debugging), ("FAILED (failures=1)", .debugging),
            ("test result: FAILED. 4 passed; 1 failed; 0 ignored", .debugging), ("** TEST FAILED **", .debugging),
            ("make: *** [all] Error 1", .debugging), ("make: *** [Makefile:2：all] 错误 1", .debugging),
            ("npm error code ELIFECYCLE", .debugging), ("npm ERR! code ELIFECYCLE", .debugging),
            ("error: could not compile `pet` due to 2 previous errors", .debugging),
            ("src/view.ts(12,5): error TS2304: Cannot find name 'x'.", .debugging),
            ("fatal: not a git repository", .debugging), ("ModuleNotFoundError: No module named 'numpy'", .debugging),
            ("main.c:3:5: 错误：‘x’ 未声明", .debugging), ("生成失败。 0 个警告 2 个错误", .debugging), ("0 个错误", .success),
            ("成功：10，失败：0", .success), ("通过 12 个，失败 0 个", .success), ("共 12 项，0 项失败", .success),
            ("共 12 项，2 项失败", .debugging), ("有 2 个测试未通过", .debugging), ("测试失败：0 个", .success),
            // A slashed zero is easily misread, and the space after a comma gets lost.
            ("Executed 24 tests,with @ failures （e unexpected） in 0.531", .success), ("Total:293 checks,ø failed", .success),
            ("100% tests passed, @ tests failed out of 5", .success), ("100% tests passed, b tests failed out of 1", .success),
            ("100% tests passed, b ) tests failed out of 5", .success), ("5 examples, 0 I failures", .success),
            ("5 examples, • failures", .success), ("5 examples， ② failures", .success), ("96% tests passed, 9 tests failed out of 124", .debugging),
            ("o failures, 5 examples", .success),
            ("5 examples,0failures", .success), ("5 examples,2failures", .debugging), ("5 examples,10failures", .debugging),
            ("Failed:     o, Passed:     5", .success), ("Step b failed", .coding), ("option e failed to load", .coding),
            // What is far apart does not belong together.
            ("Total: 5\tFailed: 0, Passed: 5", .success), ("没有更改\t构建失败", .debugging),
            // People and assistants talk about failures that did not happen.
            ("跑通了，没报错。", .coding), ("改完以后就不会报错了，可以放心合并。", .coding), ("如果报错，把日志发给我。", .coding),
            ("没有任何报错，页面正常显示。", .coding), ("这一步可能会报错，先备份一下。", .coding), ("不再报错了。", .coding),
            ("// 避免报错：先判断文件是否存在", .coding), ("要是还报错，就把第 12 行注释掉。", .coding), ("零报错，零警告。", .coding),
            ("这个函数在输入为空时会报错，所以加了判断。", .coding), ("已经修好了报错，重新跑一遍即可。", .coding),
            ("部署失败时会自动回滚。", .coding), ("我加了一条规则：构建失败就发通知。", .coding), ("失败 3 次后停止", .coding),
            ("修复了 3 个错误", .coding), ("如果测试没有通过，先看日志。", .coding), ("还没有编译成功", .coding),
            ("If the build failed, read the log.", .coding), ("# notify on build failure", .coding), ("It failed 3 times", .coding),
            ("When all tests passed, tag the release", .coding), ("error 404 means not found", .coding),
            ("程序报错了，退出码 1", .debugging), ("编译不过，报错了", .debugging), ("测试没有通过", .debugging), ("编译出错", .debugging),
            ("The build failed because of a typo", .debugging), ("the tests failed again", .debugging),
            // Source code names failures, too.
            ("import traceback", .coding), ("traceback.print_exc()", .coding), ("new TextDecoder(\"utf-8\", { fatal: true })", .coding),
            ("case FAILED:", .coding), ("return Status.FAILED", .coding), ("enum State { PENDING, FAILED, DONE }", .coding),
            ("  error: string;", .coding), ("expect(errors).toEqual([])", .coding), ("let failed = 3", .coding),
            // The newest line decides.
            ("Build failed\n$ make\nBuild succeeded", .success), ("All tests passed\n$ make\nBuild failed", .debugging),
            ("Test Suites: 1 failed, 5 passed, 6 total\nTests:       24 passed, 24 total", .debugging),
            ("Test Suites: 6 passed, 6 total\nTests:       24 passed, 24 total", .success),
            ("Tests:       1 failed, 23 passed, 24 total\nSnapshots:   3 passed, 3 total", .debugging),
            ("Tests:       24 passed, 24 total\nSnapshots:   3 passed, 3 total", .success),
            ("Test Suites: 1 failed, 5 passed, 6 total\nTests:       24 passed, 24 total\nSnapshots:   3 passed, 3 total", .debugging),
            // Several projects or two kinds of tests in one run.
            ("Executed 24 tests, with 2 failures (0 unexpected) in 0.1 (0.2) seconds\n✔ Test layers() passed after 0.001 seconds.\n"
                + "✔ Test run with 5 tests in 1 suite passed after 0.001 seconds.", .debugging),
            ("Executed 24 tests, with 0 failures (0 unexpected) in 0.1 (0.2) seconds\n✔ Test run with 5 tests in 1 suite passed after 0.001 seconds.", .success),
            ("Failed!  - Failed: 1, Passed: 4, Skipped: 0, Total: 5 - A.dll\nPassed!  - Failed: 0, Passed: 5, Skipped: 0, Total: 5 - B.dll\n"
                + "Passed!  - Failed: 0, Passed: 5, Skipped: 0, Total: 5 - C.dll", .debugging),
            ("--- FAIL: TestLayers (0.00s)\nFAIL\nFAIL\texample.com/pet/view\t0.300s\nok  \texample.com/pet/web\t0.012s", .debugging),
            ("ok  \texample.com/pet/view\t0.300s\nok  \texample.com/pet/web\t0.012s", .success),
            ("Some checks were not successful\n1 cancelled, 0 failing, 3 successful, 0 skipped, and 0 pending checks", .coding),
            // A failure that somebody explains hides older results: it is not clear how it ended.
            ("All 24 tests passed.\nI see why 2 tests failed: the time zone.", .coding), ("测试全部通过。\n构建失败了吗？", .coding),
            ("All checks have passed\nAll checks have failed", .debugging),
            ("All tests passed\nThe terminal process terminated with exit code: 1", .debugging),
            ("Build failed\nProcess finished with exit code 0", .success),
            ("Build failed\nAll tests passed on CI", .success),
            ("All 24 tests passed.\nWhy did we get fatal error: unexpectedly found nil?", .coding),
            ("测试全部通过。\n如果构建失败，看日志。", .success), ("All 24 tests passed.\nFixed 2 failing tests", .success),
            ("✖ 5 problems (2 errors, 3 warnings)\n  0 errors and 3 warnings potentially fixable with the `--fix` option.", .debugging),
            ("2 tests failed\nI've fixed the import. All 24 tests pass.", .success), ("All tests passed\nI'm sorry, the build failed again.", .debugging),
            ("Executed 24 tests, with 2 failures (0 unexpected) in 0.1 (0.2) seconds\nTest run with 0 tests passed after 0.001 seconds.", .debugging),
            // Playwright begins its summary with what failed, and ends it with what passed.
            ("  1 failed\n    [chromium] › pet.spec.ts:3:5 › shows Build failed\n  4 passed （1.2m）", .debugging),
            ("pet.spec.ts\t  1 failed\nREADME.md\t  4 passed (3.2s)", .debugging),
            ("  1 error was not a part of any test, see above for details\n  4 passed (3.2s)", .debugging),
            ("  1 failed\nme@mac pet % npx playwright test\n  1 passed (3.1s)", .success),
            ("  1 failed\n    pet.spec.ts:3:5 › layers\n  4 passed (3.2s)", .debugging), ("Build failed\n$ npm test\n  4 passed (3.2s)", .success),
            ("  1 failed\n    pet.spec.ts:3:5 › layers\n  4 passed (3.2s)\n$ npm test\n  5 passed (3.1s)", .success),
            // Source code and ordinary words are not results.
            ("func load(error: Error) { completion(error: nil) }", .coding), ("// 异常处理 no tests failed", .coding),
            ("没有报错", .coding), ("fatalError(message)", .coding), ("0 warnings", .coding), ("", .coding)
        ]
        for result in results {
            expectEqual(scene("Terminal", "com.apple.Terminal", text: result.text), result.expected, result.text)
        }
        for (lines, expected) in [(failures, PetScene.debugging), (successes, .success), (noResults, .coding)] {
            for line in lines { expectEqual(scene("Terminal", "com.apple.Terminal", text: line), expected, line) }
        }
        // A line like these must not keep the processor busy for minutes.
        for piece in ["\t", "构建失败吗", "no 1 failed ", "{1 failed "] {
            let line = String(repeating: piece, count: 5_000 / piece.count) + "error", start = clock()
            _ = scene("Terminal", "com.apple.Terminal", text: line)
            expect(clock() - start < 5 * CLOCKS_PER_SEC, "5,000 characters of “\(piece)” take too long")
        }
        for title in ["常见报错.md — wiki", "traceback.py — cpython", "failed_tests.txt"] {
            expectEqual(scene("Code", "com.microsoft.VSCode", title: title), .coding, "The file “\(title)” is not a result")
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
