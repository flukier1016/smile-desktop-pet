import Foundation

/// The config may hold somebody's models, servers, and tokens. Whatever the skin does
/// to it, nothing else may change, and removing the skin must bring everything back.
enum CodexSkinTests {
    private static func apply(_ source: String) -> String {
        do { return try CodexSkinConfig.apply(to: source) } catch { return "refused: \(error.localizedDescription)" }
    }

    private static func restore(_ source: String, from backup: String?) -> String {
        do { return try CodexSkinConfig.restore(source, from: backup) } catch { return "refused: \(error.localizedDescription)" }
    }

    static func run() {
        roundTrips()
        changesAreKept()
        worksWithoutABackup()
        misplacedValuesGo()
        colorsOfTheirOwn()
        unclearConfigsAreRefused()
    }

    private static func roundTrips() {
        let configs = [
            "",
            "model = \"x\"",
            "model = \"x\"\n\n[desktop]\nappearanceTheme = \"light\"\n",
            // A header may have spaces or a comment. A second [desktop] would break the file.
            "[desktop] # mine\nappearanceTheme = 'light' # bright\n",
            "[ desktop ]\n\n[ desktop . \"appearanceDarkChromeTheme\" ]\naccent=\"#000000\"\n",
            // The skin's values must not end up in the list that follows.
            "[desktop]\na = 1\n\n# My skills\n[[skills.config]]\npath = \"x\"\n\n[[skills.config]]\npath = \"y\"\n",
            // Text that only looks like a table or a value of the skin.
            "[desktop]\nnotes = \"\"\"\n[desktop]\nappearanceTheme = \"no\"\n\"\"\"\nlist = [\n  \"[x]\", # ]\n  'y',\n]\n",
            "[desktop]\nquote = \"a \\\" # b\" # c\ncontrast = 1\n",
            "[projects.\"/a [b]/c.d\"]\ntrust_level = \"trusted\"\n",
            "[desktop]\r\nappearanceTheme = \"light\"\r\n\r\n[tui]\r\nx = 1\r\n"
        ]
        for config in configs {
            let applied = apply(config)
            expect(!applied.hasPrefix("refused"), "\(config.debugDescription) must be accepted: \(applied)")
            expectEqual(apply(applied), applied, "A second installation must change nothing in \(config.debugDescription)")
            expectEqual(restore(applied, from: config), config, "Removing the skin must bring back every byte")
            let lines = applied.components(separatedBy: .newlines)
            let headers = lines.filter { $0.contains("appearanceDarkChromeTheme.semanticColors") }
            expectEqual(headers.count, 1, "Every table must exist once in \(config.debugDescription)")
            for line in config.components(separatedBy: .newlines) where !line.contains("light") && !line.contains("#000000") {
                expect(lines.contains(line), "“\(line)” must stay as it was")
            }
        }
        let windows = apply(configs.last!)
        expectEqual(
            windows.components(separatedBy: "\r\n").count, windows.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).count,
            "Every line must keep the line endings of the file"
        )
        expect(apply(configs[3]).hasPrefix("[desktop] # mine\nappearanceTheme = \"dark\" # bright\n"), "Comments must stay")
        expect(apply(configs[5]).contains("mascot-width-px = 96\n\n# My skills\n[[skills.config]]\npath = \"x\""), "New values belong to the end of their own table")
    }

    private static func changesAreKept() {
        let backup = "model = \"x\"\n\n[desktop]\nappearanceTheme = \"light\"\nselected-avatar-id = \"cat\"\n"
        var config = apply(backup)
        config = config.replacingOccurrences(of: "model = \"x\"", with: "model = \"y\"")
        config = config.replacingOccurrences(of: "appearanceTheme = \"dark\"", with: "appearanceTheme = \"system\"")
        config = config.replacingOccurrences(of: "\"custom:xiaoxiao\"", with: "'custom:xiaoxiao'")
        config = config.replacingOccurrences(of: "contrast = 62", with: "contrast = 70")
        config += "\n[mcp_servers.new]\ntoken = \"secret\"\n"
        expectEqual(
            restore(config, from: backup),
            "model = \"y\"\n\n[desktop]\nappearanceTheme = \"system\"\nselected-avatar-id = \"cat\"\n\n"
                + "[desktop.appearanceDarkChromeTheme]\ncontrast = 70\n\n[mcp_servers.new]\ntoken = \"secret\"\n",
            "Only the values that the skin wrote may go"
        )
        let edited = apply(backup).replacingOccurrences(of: "model = \"x\"", with: "model = \"y\"")
        expectEqual(
            restore(edited, from: backup), backup.replacingOccurrences(of: "model = \"x\"", with: "model = \"y\""),
            "No empty line may be left where the skin was"
        )
        expectEqual(restore("model = \"z\"\n", from: backup), "model = \"z\"\n", "Without the skin there is nothing to remove")
    }

    /// CodexSkin/README.md: the backup may be deleted.
    private static func worksWithoutABackup() {
        let backup = "model = \"x\"\n\n[desktop]\nappearanceTheme = \"light\"\nother = 1\n"
        expectEqual(
            restore(apply(backup), from: nil), "model = \"x\"\n\n[desktop]\nother = 1\n",
            "Without a backup, every value of the skin must go"
        )
        for value in ["\"#E15A4F\"", "'#E15A4F'"] {
            let left = "[desktop]\nappearanceTheme = \"dark\"\n\n[desktop.appearanceDarkChromeTheme]\naccent = \(value)\n"
            expectEqual(restore(left, from: nil), left, "One color alone can be the person's own, so it stays")
            let named = left.replacingOccurrences(
                of: "appearanceTheme = \"dark\"\n",
                with: "appearanceTheme = \"dark\"\nappearanceLightCodeThemeId = \"rose-pine-dawn\"\n"
            )
            expectEqual(restore(named, from: nil), "", "The theme name of the skin is enough. Tables that are empty then go, too")
        }
        let own = """
            model = "keep"

            [desktop]
            appearanceTheme = "dark"

            [desktop.appearanceDarkChromeTheme]
            accent = "#E15A4F"
            contrast = 40

            """
        expectEqual(restore(apply(own), from: own), own, "A color the person already had must come back")
        expectEqual(restore(own, from: nil), own, "And without a backup it must stay, because the skin was never there")
        var recolored = apply("model = \"keep\"\n\n[desktop]\nappearanceTheme = \"light\"\n")
        for color in ["#E15A4F", "#FFF8F0", "#25211F", "#54B79D", "#FF735F", "#72AEB7", "#C4473D", "#3A2B29", "#FFF8EF", "#2F8F78", "#D95D4F", "#3E8292"] {
            recolored = recolored.replacingOccurrences(of: color, with: "#111111")
        }
        let kept = restore(recolored, from: nil)
        expect(kept.contains("#111111") && !kept.contains("rose-pine") && !kept.contains("xiaoxiao") && !kept.contains("contrast = 62"),
               "Colors somebody changed stay, and the rest of the skin goes: \(kept)")
        expect(!restore(recolored, from: recolored).contains("rose-pine"), "A backup that still names the skin must not bring it back")
        for own in ["", "model = \"x\"", "[desktop]\nappearanceTheme = \"dark\"\n", "[desktop]\nselected-avatar-id = \"custom:cat\"\n"] {
            expectEqual(restore(own, from: nil), own, "Without the skin, a dark theme is the person's own choice")
        }
        let chosen = "[desktop]\nappearanceTheme = \"dark\"\nselected-avatar-id = \"custom:xiaoxiao\"\n"
        expectEqual(restore(apply(chosen), from: chosen), chosen, "Somebody chose the pet before, so nothing of this backup is the skin's")
        expectEqual(restore(chosen, from: nil), "[desktop]\nappearanceTheme = \"dark\"\n", "Without its colors, only the pet can be the skin's")
        let list = "[desktop]\nselected-avatar-id = \"custom:xiaoxiao\"\n\n[[themes]]\ncontrast = 62\n"
        expectEqual(restore(list, from: nil), "[desktop]\n\n[[themes]]\ncontrast = 62\n", "And a list was not written by version 1.4.1")
        // Version 1.4.1 took a backup of the installed skin when its first backup was gone.
        let useless = apply(backup).replacingOccurrences(of: "contrast = 62", with: "contrast = 70")
        expectEqual(
            restore(apply(useless), from: useless),
            "model = \"x\"\n\n[desktop]\nother = 1\n\n[desktop.appearanceDarkChromeTheme]\ncontrast = 70\n",
            "A backup that has the skin must not bring it back"
        )
    }

    /// What version 1.4.1 made of this config. It knew no lists of tables.
    private static func misplacedValuesGo() {
        let backup = "[desktop]\nappearanceTheme = \"light\"\n\n[[skills.config]]\npath = \"x\"\n\n[tui]\ny = 1\n"
        let four = "appearanceLightCodeThemeId = \"rose-pine-dawn\"\nappearanceDarkCodeThemeId = \"rose-pine-moon\"\n"
            + "selected-avatar-id = \"custom:xiaoxiao\"\navatar-overlay-mascot-width-px = 96\n"
        let old = "[desktop]\nappearanceTheme = \"dark\"\n\n[[skills.config]]\npath = \"x\"\n\n\(four)[tui]\ny = 1\n\n"
            + "[desktop.appearanceDarkChromeTheme]\naccent = \"#E15A4F\"\n"
        expectEqual(restore(old, from: backup), backup, "Values in the wrong place must go as well")
        expectEqual(apply(restore(old, from: backup)), apply(backup), "An upgrade must put them in the right place")
        expectEqual(
            restore(old, from: nil), backup.replacingOccurrences(of: "[desktop]\nappearanceTheme = \"light\"\n\n", with: ""),
            "And without a backup, too"
        )
        let own = "[[themes]]\ncontrast = 62\n"
        expectEqual(restore(apply(own) + "\n[[themes]]\ncontrast = 62\n", from: own), own + "\n" + own, "A list of the person stays as it is")

        // It did not know a header with a comment, either.
        let mine = "[desktop.appearanceDarkChromeTheme]\naccent = \"#000000\"\n\n[tui] # mine\ny = 1\n"
        let mixed = mine.replacingOccurrences(of: "#000000", with: "#E15A4F")
            + "\ncontrast = 62\nink = \"#FFF8F0\"\nopaqueWindows = false\nsurface = \"#25211F\"\n\n[desktop]\nappearanceTheme = \"dark\"\n"
        expectEqual(restore(mixed, from: mine), mine + "\n", "Values below a header with a comment must go")
        expectEqual(restore(apply(restore(mixed, from: mine)), from: mine), mine, "Also after an update")
        let backupWithSkin = restore(mixed, from: nil)
        expect(!backupWithSkin.contains("#25211F"), "Without a backup, the values in the wrong place must go, too")
        expectEqual(restore(apply(mixed), from: mixed), backupWithSkin, "A backup with the skin in the wrong place must not bring it back")

        let noted = "[desktop.appearanceDarkChromeTheme]\naccent = \"#000000\"\n\n[mine] # notes\naccent = \"#E15A4F\"\ncontrast = 62\n"
        expectEqual(restore(noted, from: nil), noted, "A key under a header with a comment is not the skin's")
        let listed = "[desktop.appearanceDarkChromeTheme]\naccent = \"#000000\"\n\n[[palette]]\naccent = \"#E15A4F\"\ncontrast = 62\n"
        expectEqual(restore(listed, from: nil), listed, "And neither is a key under a list")
        let later = apply("[desktop]\nappearanceTheme = \"light\"\n") + "\n[mine] # notes\nskill = \"#3E8292\"\n"
        expect(restore(later, from: nil).contains("skill = \"#3E8292\""), "A key added after the skin stays when the skin goes")
    }

    /// Somebody may like one of the colors, or have made a theme from them.
    private static func colorsOfTheirOwn() {
        for own in [
            "[desktop]\nappearanceTheme = \"dark\"\n\n[themes.mine]\naccent = \"#E15A4F\"\n",
            "accent = \"#E15A4F\"\n\n[desktop]\nappearanceTheme = \"dark\"\n",
            "[[themes]]\naccent = \"#E15A4F\"\n\n[desktop]\nappearanceTheme = \"dark\"\n",
            "[desktop]\nappearanceTheme = \"dark\"\n\n[tui] # mine\naccent = \"#E15A4F\"\n"
        ] {
            expectEqual(restore(apply(own), from: own), own, "Colors in another table are not the skin's: \(own)")
            expectEqual(restore(own, from: nil), own, "And they do not mean that the skin is there: \(own)")
        }
    }

    private static func unclearConfigsAreRefused() {
        for (config, line, reason) in [
            // Valid, but a [desktop] table on top of these would make the file invalid.
            ("desktop.appearanceTheme = \"light\"\n", 1, "not written as a [table]"),
            ("desktop = { appearanceTheme = \"light\" }\n", 1, "not written as a [table]"),
            ("x = 1\n\n[desktop]\nappearanceDarkChromeTheme.accent = \"#000\"\n", 4, "not written as a [table]"),
            ("[desktop.appearanceDarkChromeTheme]\nsemanticColors = { skill = \"#000\" }\n", 2, "not written as a [table]"),
            ("[[desktop]]\na = 1\n", 1, "is a list"),
            ("[\"\\u0064esktop\"]\n", 1, "not supported"),
            // Broken already. Better not to touch these.
            ("[desktop]\na = 1\n[desktop]\nb = 2\n", 3, "defined twice"),
            ("[desktop\n", 1, "not supported"),
            ("[desktop] x\n", 1, "unexpected text"),
            ("just words\n", 1, "neither"),
            ("a =\n", 1, "missing"),
            ("a = \"open\n", 1, "never ends"),
            ("a = \"\"\"open\n\n", 1, "never ends"),
            ("a = 1]\n", 1, "bracket too many")
        ] {
            let result = apply(config)
            expect(result.hasPrefix("refused: Line \(line): ") && result.contains(reason), "\(config.debugDescription) must be refused in line \(line): \(result.debugDescription)")
            expect(restore(config, from: "").hasPrefix("refused"), "\(config.debugDescription) must not be edited on removal either")
        }
    }
}
