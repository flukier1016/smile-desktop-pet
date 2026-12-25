import AppKit

enum PetControllerTests {
    static func run(sprite: NSImage) {
        greetingSurvivesASlowWindow(sprite)
        sizesMatchTheirLabels(sprite)
        hidingKeepsThePlace(sprite)
        quietModeIgnoresClicks(sprite)
        previewCanAlwaysEnd(sprite)
        permissionDecidesAboutOCR(sprite)
        unseenPetDoesNotLook(sprite)
        menuKnowsThatAPauseIsOver(sprite)
        fortuneAndNewsAreBothShown(sprite)
        walkingFitsAnyScreen(sprite)
        midnightClearsTheMenu(sprite)
        placement()
        reactionsMoveThePet(sprite)
        partiesAreNotCutShort(sprite)
        previewsNeverStick(sprite)
        anyOrderOfClicksEndsWell(sprite)
        settingsKnowThePermission(sprite)
        smallTalkFollowsTheSwitches(sprite)
        savedPlaceIsRestored(sprite)
        walkingMovesThePet(sprite)
    }

    private static func reactionsMoveThePet(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let controller = host.controller!
        expect(host.pose(0.1) { controller.tapped(at: NSPoint(x: 160, y: 60)) }.lift > 10, "A poke must bounce")
        expect(host.pose(0.05) { controller.praise() }.turn > 2, "Praise must wiggle")
        expect(host.pose(0.2) { controller.doubleTapped() }.turn > 150, "A double click must spin")
        expect(host.pose(0.05) { host.preview(.debugging) }.turn > 2, "A failed build must shake the pet")
        expect(host.pose(0.2) { host.preview(.success) }.turn > 150, "A passed build must spin the pet")
        expect(host.pose(0.1) { host.preview(.email) }.lift > 10, "A busy scene must bounce")
        expect(host.pose(0.05) { host.preview(.music) }.turn > 2, "Music must make the pet dance")
        controller.stop()
    }

    private static func partiesAreNotCutShort(_ sprite: NSImage) {
        let cares: [(name: String, give: (PetController) -> Void)] = [
            ("pat", { $0.pat() }), ("feed", { $0.feed() }), ("praise", { $0.praise() }), ("fortune", { $0.fortune() })
        ]
        for last in cares {
            let host = PetHost(sprite: sprite)
            for care in cares where care.name != last.name { care.give(host.controller) }
            let turn = host.pose(0.2) { last.give(host.controller) }.turn
            expect(turn > 150, "Completing the day with “\(last.name)” must spin the pet, not only \(Int(turn))°")
            host.controller.stop()
        }
    }

    private static func previewsNeverStick(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose(Tag.awareness)
        host.preview(.gaming)
        let chosen = { PetScene.allCases.filter { scene in
            let (menu, item) = host.item { $0.representedObject as? String == scene.rawValue }!
            menu.update()
            return item.state == .on
        } }
        expectEqual(chosen(), [.gaming], "The menu must check the scene in preview")
        var state = host.controller.makeControlCenterState()
        expectEqual("\(state.appName) · \(state.source)", "手动预览 · 不读取前台 App", "A preview has nothing to do with an app")
        host.choose(Tag.awareness)
        expectEqual(host.controller.currentScene, .companion, "Turning awareness on must end a preview, too")
        expectEqual(chosen(), [], "Nothing is in preview any more")

        host.choose(Tag.awareness)
        host.preview(.gaming)
        host.choose(Tag.pause)
        state = host.controller.makeControlCenterState()
        expectEqual(state.appName, "自动感知已关闭", "No app may be named while awareness is off")
        host.controller.stop()
    }

    /// Clicks through the menu in any order. The scene must always be the one that the
    /// switches ask for.
    private static func anyOrderOfClicksEndsWell(_ sprite: NSImage) {
        var seed: UInt64 = 42
        func random(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % count
        }
        let apps: [(app: ForegroundApp?, scene: PetScene)] = [(nil, .companion), (.music, .music), (.mail, .email), (.zoom, .meeting)]
        let host = PetHost(sprite: sprite) { $0.permission = true }
        let engine = host.controller.awarenessEngine!
        var (current, history) = (0, [String]())
        for _ in 0..<400 {
            let before = host.controller.currentScene
            switch random(9) {
            case 0: history.append("awareness"); host.choose(Tag.awareness)
            case 1: history.append("pause"); if host.isEnabled(Tag.pause) { host.choose(Tag.pause) }
            case 2: history.append("ocr"); if host.isEnabled(Tag.ocr) { host.choose(Tag.ocr) }
            case 3: history.append("quiet"); host.choose(Tag.quiet)
            case 4: history.append("hide"); host.controller.hideForFiveMinutes()
            case 5: history.append("back"); host.controller.bringBack()
            case 6, 7:
                let scene = [PetScene.gaming, .companion, .meeting][random(3)]
                history.append("preview \(scene)")
                host.preview(scene)
            default:
                current = random(apps.count)
                history.append("app \(current)")
                host.open(apps[current].app, after: [20, 1900][random(2)])
            }
            let wanted: PetScene
            if let preview = engine.selectedManualScene {
                wanted = preview
            } else if !engine.isEnabled || (!host.visible && history.last == "awareness") {
                wanted = .companion
            } else {
                wanted = engine.isPaused || !host.visible ? before : apps[current].scene
            }
            let scene = host.controller.currentScene
            expectEqual(scene, wanted, "After \(history.suffix(6).joined(separator: ", "))")
            expect(host.title(Tag.scene).hasSuffix(scene.title), "The menu must name the scene \(scene)")
            if scene != wanted { break }
        }
        host.controller.stop()
    }

    private static func settingsKnowThePermission(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite) {
            $0.defaults.set(true, forKey: "screenOCREnabled")
            $0.defaults.set(false, forKey: "awarenessEnabled")
            $0.permission = true
        }
        expect(host.controller.makeControlCenterState().hasScreenPermission, "A granted permission must not be asked for")
        host.permission = false
        expect(!host.controller.makeControlCenterState().hasScreenPermission, "A withdrawn permission must be noticed")
        expectEqual(host.looks.window, 0, "Nothing may be read while awareness is off")
        host.controller.stop()
    }

    private static func smallTalkFollowsTheSwitches(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let view = host.controller.petView!
        view.showMessages([])
        host.controller.idleTimer?.fire()
        expect(PetScene.companion.idlePhrases.contains(view.message ?? ""), "The pet must chat now and then")
        host.choose(Tag.quiet)
        expect(host.controller.idleTimer == nil, "Quiet mode must stop the chatter")
        host.choose(Tag.quiet)
        expect(host.controller.idleTimer != nil, "The chatter must come back after quiet mode")

        host.choose(Tag.passThrough)
        expect(host.controller.panel.ignoresMouseEvents && host.isOn(Tag.passThrough), "Clicks must pass through the pet")
        view.showMessages([])
        host.controller.idleMoment()
        expectEqual(view.message, nil, "A pet that nobody can touch must not ask for attention")
        host.choose(Tag.passThrough)
        expect(!host.controller.panel.ignoresMouseEvents && !host.isOn(Tag.passThrough), "The pet must take clicks again")

        host.controller.hideForFiveMinutes()
        expect(host.controller.idleTimer == nil, "A hidden pet must not chat")
        host.controller.bringBack()
        expect(host.visible && host.controller.petView.isActive, "“叫她回来” must show the pet")
        host.controller.stop()
    }

    private static func savedPlaceIsRestored(_ sprite: NSImage) {
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let place = NSPoint(x: visible.minX + 60, y: visible.minY + 80)
        let corner = PetPlacement.corner(for: NSSize(width: 240, height: 323), in: visible)
        for (x, y, expected) in [
            (place.x, place.y, place),
            // Preferences can be damaged. AppKit raises an exception for places like these.
            (CGFloat.nan, 80, corner), (60, .infinity, corner), (1e300, 80, corner)
        ] {
            let host = PetHost(sprite: sprite) {
                $0.defaults.set(Double(x), forKey: "petX")
                $0.defaults.set(Double(y), forKey: "petY")
            }
            expectEqual(host.controller.panel.frame.origin, expected, "The pet saved at \(x), \(y)")
            expectEqual(host.defaults.double(forKey: "petX"), expected.x, "A usable place must be saved")
            host.controller.stop()
        }
    }

    private static func walkingMovesThePet(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let start = host.controller.panel.frame.origin
        host.controller.takeAWalk()
        expect(host.controller.petView.walking, "The pet must hop while it walks")
        expectSoon({ !host.controller.petView.walking }, "The walk must end")
        let goal = host.controller.panel.frame.origin
        expect(goal != start, "The pet must arrive somewhere else")
        expectEqual(host.defaults.double(forKey: "petX"), goal.x, "The new place must be saved")

        host.controller.takeAWalk()
        host.controller.takeAWalk()
        pump(0.3)
        expect(host.controller.petView.walking, "The end of the first walk must not stop the second one")
        host.controller.stop()

        // Whatever happens during a walk must not be undone by the rest of it.
        let grab = NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
        let interruptions: [(name: String, action: (PetHost) -> Void)] = [
            ("A new size", { $0.choose(Tag.large) }),
            ("“叫她回来”", { $0.controller.bringBack() }),
            ("Hiding", { $0.controller.hideForFiveMinutes() }),
            ("Grabbing the pet", { $0.controller.petView.mouseDown(with: grab) })
        ]
        let walkers = interruptions.map { _ in PetHost(sprite: sprite) }
        walkers.forEach { $0.controller.takeAWalk() }
        pump(0.2)
        for (walker, interruption) in zip(walkers, interruptions) {
            interruption.action(walker)
            expect(!walker.controller.petView.walking, "\(interruption.name) must end the walk")
        }
        let places = walkers.map { $0.controller.panel.frame }
        pump(1.6)
        for (index, walker) in walkers.enumerated() {
            expectEqual(walker.controller.panel.frame, places[index], "\(interruptions[index].name) must win over the walk")
            let size = index == 0 ? NSSize(width: 320, height: 430) : NSSize(width: 240, height: 323)
            expectEqual(walker.controller.panel.frame.size, size, "\(interruptions[index].name) must not deform the pet")
            walker.controller.stop()
        }
    }

    private static func greetingSurvivesASlowWindow(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite) { ($0.showsImmediately, $0.application) = (false, .mail) }
        expectEqual(host.particles, 0, "Nothing may play before the window is visible")
        host.visible = true
        host.controller.petView.refreshActivity()
        expectEqual(host.particles, 10, "The launch greeting must play once the window is visible")
        expectEqual(host.controller.currentScene, .email, "The app in front is noticed at once")
        let lines = host.remainingLines()
        expectEqual(lines.first, "嗨！戳戳我，或者右键看看～", "The app in front must not cut the greeting short")
        expect(lines.count == 2 && PetScene.email.arrivalPhrases.contains(lines[1]), "The new scene speaks after it: \(lines)")

        host.controller.hideForFiveMinutes()
        (host.showsImmediately, host.application) = (true, .music)
        host.scheduled.last?.work.perform()
        expectEqual(host.controller.currentScene, .music, "Back again, the pet looks at once")
        expectEqual(host.controller.petView.message, "我回来啦！", "The new scene must not replace this line, either")
        host.controller.stop()
    }

    private static func sizesMatchTheirLabels(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        expectEqual(host.controller.panel.frame.size, NSSize(width: 240, height: 323), "The default size is 75%")
        expect(host.isOn(Tag.standard), "75% must be checked by default")
        host.choose(Tag.large)
        expectEqual(host.controller.panel.frame.size, NSSize(width: 320, height: 430), "100%")
        expectEqual(host.defaults.double(forKey: "petScale"), 1, "The size must be saved")
        host.controller.adjustScale(by: -10)
        expect(![Tag.mini, Tag.standard, Tag.large].contains(where: host.isOn), "A size in between is no preset")
        host.controller.stop()

        let upgraded = PetHost(sprite: sprite) { $0.defaults.set(0.74, forKey: "petScale") }
        expect(upgraded.isOn(Tag.standard), "The standard size saved by 1.4.1 must still count as standard")
        upgraded.controller.stop()
        let broken = PetHost(sprite: sprite) { $0.defaults.set(Double.infinity, forKey: "petScale") }
        expect(broken.isOn(Tag.standard), "An unusable saved size must fall back to the standard size")
        broken.controller.stop()
    }

    private static func hidingKeepsThePlace(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let place = NSPoint(x: visible.minX + 40, y: visible.minY + 60)
        host.controller.panel.setFrameOrigin(place)
        host.controller.savePosition()

        host.controller.hideForFiveMinutes()
        expect(!host.visible && !host.controller.petView.isActive, "The pet must hide")
        expectEqual(host.scheduled.last?.delay, 300, "The pet must come back after five minutes")
        host.scheduled.last?.work.perform()
        expect(host.visible, "The pet must return by itself")
        expectEqual(host.controller.panel.frame.origin, place, "The pet must return to where it was")
        expectEqual(host.defaults.double(forKey: "petX"), place.x, "Hiding must not overwrite the saved place")

        host.controller.hideForFiveMinutes()
        host.controller.feed()
        expect(host.visible, "Feeding the pet from a menu must bring it back")
        expect(host.scheduled.last!.work.isCancelled, "An early return must cancel the timer")
        host.controller.hideForFiveMinutes()
        host.preview(.meeting)
        expect(host.visible, "A preview must be visible")
        host.controller.stop()
    }

    private static func quietModeIgnoresClicks(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose(Tag.quiet)
        expect(host.isOn(Tag.quiet), "Quiet mode must be checked")
        host.controller.tapped(at: NSPoint(x: 160, y: 300))
        host.controller.doubleTapped()
        expectEqual(host.experience, 0, "Clicks in quiet mode must not count")
        expectEqual(host.sounds, [], "Quiet mode must be silent")
        expectEqual(host.scheduled.last?.delay, 600, "Quiet mode must last ten minutes")
        host.scheduled.last?.work.perform()
        expect(!host.isOn(Tag.quiet), "Quiet mode must end by itself")
        host.controller.doubleTapped()
        expect(host.experience > 0 && host.sounds == ["Glass"], "Clicks must count again after quiet mode")
        host.controller.stop()
    }

    private static func previewCanAlwaysEnd(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.preview(.debugging)
        expectEqual(host.controller.currentScene, .debugging, "Preview")
        host.choose(Tag.pause)
        expect(host.controller.currentScene != .debugging, "Ending a preview must return to the detected scene at once")

        host.preview(.meeting)
        host.choose(Tag.awareness)
        expectEqual(host.controller.currentScene, .companion, "Turning awareness off must end a preview")
        expectEqual(host.title(Tag.pause), "⏸ 暂停感知 30 分钟", "Nothing is left to resume")
        expect(!host.isEnabled(Tag.pause), "There is nothing to pause while awareness is off")
        expect(!host.isEnabled(Tag.ocr) && !host.isEnabled(Tag.fastOCR), "OCR needs awareness")

        let looks = host.looks.app
        host.preview(.jailWork)
        expectEqual(host.controller.currentScene, .jailWork, "A preview must work without awareness")
        expectEqual(host.looks.app, looks, "Without awareness, a preview must not look at the app in front")
        expectEqual(host.title(Tag.source), "来源：手动预览", "The menu must not name an app for a preview")
        expect(host.isEnabled(Tag.pause), "A preview without awareness must be possible to end")
        expectEqual(host.title(Tag.pause), "▶️ 结束预览", "The item must say what it does")
        host.choose(Tag.pause)
        expectEqual(host.controller.currentScene, .companion, "Ending the preview must restore the companion")
        host.choose(Tag.awareness)
        expect(host.isEnabled(Tag.ocr) && host.isEnabled(Tag.pause), "Awareness must bring its items back")
        host.controller.stop()
    }

    private static func permissionDecidesAboutOCR(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose(Tag.ocr)
        expectEqual(host.alerts, ["需要屏幕录制权限"], "A missing permission must be explained")
        expect(!host.controller.awarenessEngine.isOCREnabled && !host.isOn(Tag.ocr), "“暂不开启” must leave OCR off")
        host.permission = true
        host.choose(Tag.ocr)
        expect(host.controller.awarenessEngine.isOCREnabled && host.isEnabled(Tag.fastOCR), "OCR must turn on with permission")
        host.controller.stop()

        // MANUAL.md: allow it in the settings, start the pet again, and OCR works.
        let granting = PetHost(sprite: sprite) { $0.answer = .alertFirstButtonReturn }
        granting.application = ForegroundApp(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", processIdentifier: 8)
        granting.choose(Tag.ocr)
        expectEqual(granting.opened.count, 1, "“打开系统设置” must open the settings")
        expect(granting.isOn(Tag.ocr) && granting.looks.window == 0, "OCR must wait for the permission")
        expectEqual(granting.title(Tag.source), "来源：OCR 等待屏幕权限", "The menu must say what is missing")
        granting.controller.stop()
        let restarted = PetHost(sprite: sprite) {
            $0.defaults.set(granting.defaults.bool(forKey: "screenOCREnabled"), forKey: "screenOCREnabled")
            $0.permission = true
            $0.application = granting.application
        }
        expectEqual(restarted.looks.window, 1, "After a restart with permission, OCR must start by itself")
        restarted.controller.stop()
    }

    private static func unseenPetDoesNotLook(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite) {
            $0.showsImmediately = false
            $0.permission = true
            $0.defaults.set(true, forKey: "screenOCREnabled")
            $0.application = ForegroundApp(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", processIdentifier: 8)
        }
        expect(host.looks == (0, 0), "Started behind a locked screen, the pet must not look at anything")
        host.visible = true
        host.controller.petView.refreshActivity()
        expect(host.looks.app > 0 && host.looks.window == 1, "The pet must look as soon as it is seen")
        host.controller.hideForFiveMinutes()
        let looks = host.looks
        host.time += 60
        host.controller.awarenessEngine.refreshNow()
        expect(host.looks == looks, "A hidden pet must not look")
        host.controller.stop()
    }

    private static func menuKnowsThatAPauseIsOver(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose(Tag.pause)
        expectEqual(host.title(Tag.pause), "▶️ 恢复自动切换", "A pause can be ended")
        host.controller.hideForFiveMinutes()
        host.time += 1801
        host.controller.menuNeedsUpdate(host.controller.statusMenu)
        expectEqual(host.title(Tag.pause), "⏸ 暂停感知 30 分钟", "The menu must notice that the pause ran out")
        host.controller.stop()
    }

    private static func fortuneAndNewsAreBothShown(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.controller.pat()
        host.controller.feed()
        host.controller.praise()
        host.controller.fortune()
        let view = host.controller.petView!
        expect(view.message?.hasPrefix(CompanionDailyContent.fortune()) == true, "The fortune itself must be shown")
        host.controller.idleMoment()
        expect(view.message?.hasPrefix(CompanionDailyContent.fortune()) == true, "Small talk must not cut the fortune short")
        var shown = [view.message]
        for _ in 0..<3 {
            view.messageTimer?.fire()
            shown.append(view.message)
        }
        expectEqual(shown[1], "今日照顾全部完成！连续 1 天 🔥", "Then the finished day")
        expectEqual(shown[2], "升级啦！Lv.2 · 熟悉同桌 ✨", "Then the new level")
        expectEqual(shown[3], nil, "Then silence")
        host.controller.stop()
    }

    private static func walkingFitsAnyScreen(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite) { $0.reducesMotion = true }
        host.controller.takeAWalk()
        expect(!host.controller.petView.walking, "Reduce Motion must move the pet without a walking animation")
        expectEqual(
            host.defaults.double(forKey: "petX"), host.controller.panel.frame.origin.x,
            "The new place must be saved"
        )
        host.controller.stop()
    }

    private static func midnightClearsTheMenu(_ sprite: NSImage) {
        let host = PetHost(sprite: sprite)
        host.choose(Tag.awareness)
        host.controller.feed()
        expect(host.title(Tag.companion).hasSuffix("1/4"), "Feeding must show in the menu")
        // As if the care had been given yesterday.
        host.defaults.set("2026-01-01", forKey: "companion.dayStamp")
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        pump()
        expect(host.title(Tag.companion).hasSuffix("0/4"), "A new day must reach the menu without awareness")
        host.controller.stop()
    }

    private static func placement() {
        let pet = NSSize(width: 320, height: 430)
        let desk = NSRect(x: -1440, y: 25, width: 1440, height: 875)
        expectEqual(PetPlacement.corner(for: pet, in: desk), NSPoint(x: -344, y: 45), "Corner of a second screen")
        expectEqual(
            PetPlacement.clamp(NSPoint(x: 5000, y: -900), size: pet, in: desk),
            NSPoint(x: -320, y: 25), "A place on a missing screen"
        )
        let tiny = NSRect(x: 0, y: 0, width: 300, height: 200)
        expectEqual(PetPlacement.clamp(NSPoint(x: 50, y: 50), size: pet, in: tiny), .zero, "A screen smaller than the pet")
        for _ in 0..<50 {
            expectEqual(PetPlacement.stroll(for: pet, in: tiny), .zero, "A walk on a tiny screen")
            let step = PetPlacement.stroll(for: pet, in: desk)
            expectEqual(PetPlacement.clamp(step, size: pet, in: desk), step, "A walk must stay on the screen")
        }
    }
}
