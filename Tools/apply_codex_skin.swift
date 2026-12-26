import Foundation

/// Edits somebody's Codex config, which may also hold their models, servers, and
/// tokens. So it changes only the values listed here, keeps every other character,
/// and refuses to write when the file defines these tables in a way it cannot edit.
enum CodexSkinConfig {
    static let skin: [(table: [String], values: [(key: String, value: String)])] = [
        (["desktop"], [
            ("appearanceLightCodeThemeId", "\"rose-pine-dawn\""),
            ("appearanceDarkCodeThemeId", "\"rose-pine-moon\""),
            ("appearanceTheme", "\"dark\""),
            ("selected-avatar-id", "\"custom:xiaoxiao\""),
            ("avatar-overlay-mascot-width-px", "96")
        ]),
        (["desktop", "appearanceDarkChromeTheme"], [
            ("accent", "\"#E15A4F\""),
            ("contrast", "62"),
            ("ink", "\"#FFF8F0\""),
            ("opaqueWindows", "false"),
            ("surface", "\"#25211F\"")
        ]),
        (["desktop", "appearanceDarkChromeTheme", "semanticColors"], [
            ("diffAdded", "\"#54B79D\""),
            ("diffRemoved", "\"#FF735F\""),
            ("skill", "\"#72AEB7\"")
        ]),
        (["desktop", "appearanceLightChromeTheme"], [
            ("accent", "\"#C4473D\""),
            ("contrast", "52"),
            ("ink", "\"#3A2B29\""),
            ("opaqueWindows", "false"),
            ("surface", "\"#FFF8EF\"")
        ]),
        (["desktop", "appearanceLightChromeTheme", "semanticColors"], [
            ("diffAdded", "\"#2F8F78\""),
            ("diffRemoved", "\"#D95D4F\""),
            ("skill", "\"#3E8292\"")
        ])
    ]

    struct Unsupported: LocalizedError {
        let line: Int
        let reason: String
        var errorDescription: String? { "Line \(line): \(reason)." }
    }

    // MARK: - Editing

    static func apply(to source: String) throws -> String {
        var statements = try parse(source)
        let ending = source.unicodeScalars.contains("\r") ? "\r" : ""
        for (table, values) in skin {
            if !statements.contains(where: { $0.kind == .table(table) }) {
                if statements.last?.isBlank == false { statements.append(Statement(after: ending)) }
                statements.append(Statement(kind: .table(table), before: "[\(table.joined(separator: "."))]", after: ending))
            }
            for (key, value) in values {
                if let index = pair(key, in: table, of: statements) {
                    statements[index].value = value
                } else {
                    // Behind the last value, so that a comment above the next table stays there.
                    let body = self.body(of: table, in: statements)!
                    let last = body.last { statements[$0].isPair } ?? body.lowerBound - 1
                    statements.insert(Statement(kind: .pair([key]), before: "\(key) = ", value: value, after: ending), at: last + 1)
                }
            }
        }
        return text(statements)
    }

    /// Takes back what `apply` wrote. A value that was changed since then belongs to
    /// the person now, and so does everything else that is new in the file. Without a
    /// backup, the values that the skin replaced are unknown, so Codex uses its own.
    static func restore(_ source: String, from backup: String?) throws -> String {
        guard let backup = try backup ?? (isInstalled(in: source) ? "" : nil) else { return try withoutPet(source) }
        // Version 1.4.1 also took a backup when the skin was there already.
        // Those copies stay in the backup even after a later install writes the keys
        // into the table itself, so the backup is what still names them.
        let copied = try parse(backup)
        let leftovers = misplaced(in: copied).map { copied[$0] }
        return try takeBack(source, from: isInstalled(in: backup) ? takeBack(backup, from: "") : backup, leftovers: leftovers)
    }

    private static func takeBack(_ source: String, from backup: String, leftovers: [Statement] = []) throws -> String {
        if let applied = try? apply(to: backup), applied == source { return backup }
        let original = try parse(backup)
        var statements = try parse(source)
        let known = misplaced(in: original)
        let loose = misplaced(in: statements)
        for index in statements.indices.reversed() where loose.contains(index) || leftovers.contains(where: {
            statements[index].kind == $0.kind && isSame(statements[index].value, $0.value)
        }) {
            let already = known.contains { original[$0].kind == statements[index].kind && isSame(original[$0].value, statements[index].value) }
            if !already, inOverlookedRegion(index, of: statements) { statements.remove(at: index) }
        }
        for (table, values) in skin.reversed() {
            for (key, value) in values {
                guard let index = pair(key, in: table, of: statements), isSame(statements[index].value, value) else { continue }
                if let old = pair(key, in: table, of: original) {
                    statements[index].value = original[old].value
                } else {
                    statements.remove(at: index)
                }
            }
            // Only a table that the skin added, and only once nothing is left in it.
            guard body(of: table, in: original) == nil, let body = body(of: table, in: statements),
                  body.allSatisfy({ statements[$0].isBlank }) else { continue }
            statements.removeSubrange(body.lowerBound - 1..<body.upperBound)
            if body.lowerBound > statements.count, statements.last?.isBlank == true { statements.removeLast() }
        }
        return text(statements)
    }

    /// Many people have a dark theme, and one of these colors can be theirs as well.
    /// The theme names are the skin's own. Two of its colors, or one beside the pet,
    /// say the same. A single color does not.
    private static func isInstalled(in source: String) throws -> Bool {
        let statements = try parse(source)
        let written = statements.filter(\.isPair)
        if written.contains(where: { statement in
            skin[0].values.contains { key, value in
                (key == "appearanceLightCodeThemeId" || key == "appearanceDarkCodeThemeId")
                    && statement.kind == .pair([key]) && isSame(statement.value, value)
            }
        }) { return true }
        let places = skin.flatMap { table, values in values.compactMap { pair($0.key, in: table, of: statements) } }
        let colors = skin.flatMap(\.values).filter { $0.value.hasPrefix("\"#") }
        func colored(_ index: Int) -> Bool {
            colors.contains { statements[index].kind == .pair([$0.key]) && isSame(statements[index].value, $0.value) }
        }
        let placed = places.filter(colored).count, loose = misplaced(in: statements).filter(colored).count
        let pet = pair("selected-avatar-id", in: ["desktop"], of: statements).map {
            isSame(statements[$0].value, "\"custom:xiaoxiao\"")
        } ?? false
        // A color under a header the skin does not own counts only beside a color in its own table.
        return placed >= 2 || (pet && placed >= 1) || (placed >= 1 && loose >= 1)
    }

    /// Without the colors, somebody may have chosen the pet by hand. Its files are about to go.
    private static func withoutPet(_ source: String) throws -> String {
        var statements = try parse(source)
        guard let index = pair("selected-avatar-id", in: ["desktop"], of: statements),
              isSame(statements[index].value, "\"custom:xiaoxiao\"") else { return source }
        statements.remove(at: index)
        return text(statements)
    }

    /// Version 1.4.1 overlooked the header of a [[list]], and one with a comment behind it. What
    /// was missing in a table above such a header, it wrote below it. A key that table already
    /// has belongs to whoever wrote it later.
    private static func misplaced(in statements: [Statement]) -> [Int] {
        var missing: [(key: String, value: String)] = [], isOverlooked = false
        return statements.indices.filter { index in
            let statement = statements[index]
            if statement.isHeader {
                isOverlooked = statement.isListHeader || !statement.after.allSatisfy(\.isWhitespace)
                if !isOverlooked, case .table(let table) = statement.kind {
                    missing = (skin.first { $0.table == table }?.values ?? []).filter { pair($0.key, in: table, of: statements) == nil }
                } else if !isOverlooked {
                    missing = []
                }
            }
            return isOverlooked && missing.contains { statement.kind == .pair([$0.key]) && isSame(statement.value, $0.value) }
        }
    }

    /// The pairs after a header version 1.4.1 could not see, up to the next header it could.
    private static func inOverlookedRegion(_ index: Int, of statements: [Statement]) -> Bool {
        var overlooked = false
        for cursor in statements.indices where cursor <= index {
            if statements[cursor].isHeader {
                overlooked = statements[cursor].isListHeader || !statements[cursor].after.allSatisfy(\.isWhitespace)
            }
        }
        return overlooked && statements[index].isPair
    }

    /// Codex may have saved the same value with the other kind of quotes.
    private static func isSame(_ value: String, _ other: String) -> Bool {
        value == other || value == "'\(other.dropFirst().dropLast())'" && other.hasPrefix("\"")
    }

    /// The statements between the header of a table and the next one.
    private static func body(of table: [String], in statements: [Statement]) -> Range<Int>? {
        guard let header = statements.firstIndex(where: { $0.kind == .table(table) }) else { return nil }
        let end = statements[(header + 1)...].firstIndex { $0.isHeader } ?? statements.count
        return header + 1..<end
    }

    private static func pair(_ key: String, in table: [String], of statements: [Statement]) -> Int? {
        body(of: table, in: statements)?.first { statements[$0].kind == .pair([key]) }
    }

    private static func text(_ statements: [Statement]) -> String { statements.map { $0.text + "\n" }.joined() }

    // MARK: - Reading

    /// One line, or several for a value that spans lines. Nothing of it gets lost.
    struct Statement {
        enum Kind: Equatable {
            case blank, comment
            case table([String])
            case listOfTables([String])
            case pair([String])
        }
        var kind = Kind.blank
        var before = ""
        var value = ""
        var after = ""

        var text: String { before + value + after }
        var isBlank: Bool { kind == .blank }
        var isPair: Bool { if case .pair = kind { return true } else { return false } }
        var isHeader: Bool {
            switch kind {
            case .table, .listOfTables: return true
            default: return false
            }
        }
        var isListHeader: Bool { if case .listOfTables = kind { return true } else { return false } }
    }

    static func parse(_ source: String) throws -> [Statement] {
        // To Swift, "\r\n" is one character, and searching for "\n" would miss it.
        let lines = source.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var statements: [Statement] = []
        var table: [String]? = []
        var index = 0
        while index < lines.count {
            let (number, line) = (index + 1, lines[index])
            func refuse(_ reason: String) -> Unsupported { Unsupported(line: number, reason: reason) }
            var scanner = Scanner(line)
            index += 1
            scanner.skipSpace()
            if scanner.isAtEnd {
                statements.append(Statement(after: line))
            } else if scanner.peek == "#" {
                statements.append(Statement(kind: .comment, before: line))
            } else if scanner.take("[") {
                let isList = scanner.take("[")
                guard let path = scanner.path(), scanner.take("]"), !isList || scanner.take("]") else {
                    throw refuse("this table name is not supported")
                }
                let name = scanner.taken
                guard scanner.isCommentOrEnd else { throw refuse("unexpected text after a table name") }
                let kind = isList ? Statement.Kind.listOfTables(path) : .table(path)
                try check(kind, in: statements, refuse)
                statements.append(Statement(kind: kind, before: name, after: scanner.rest))
                table = isList ? nil : path
            } else {
                guard let path = scanner.path(), scanner.take("=") else { throw refuse("neither a table nor a value") }
                scanner.skipSpace()
                let before = scanner.taken
                while !(try scanner.takeValue(refuse)) {
                    guard index < lines.count else { throw refuse("this value never ends") }
                    scanner.append("\n" + lines[index])
                    index += 1
                }
                let value = String(scanner.taken.unicodeScalars.dropFirst(before.unicodeScalars.count))
                guard !value.isEmpty else { throw refuse("this value is missing") }
                if let table { try check(table, path, refuse) }
                statements.append(Statement(kind: .pair(path), before: before, value: value, after: scanner.rest))
            }
        }
        // The text after the last line break is no line of its own.
        if statements.last?.text.isEmpty == true { statements.removeLast() }
        return statements
    }

    private static func check(
        _ header: Statement.Kind, in statements: [Statement], _ refuse: (String) -> Unsupported
    ) throws {
        switch header {
        case .table(let path) where skin.contains(where: { $0.table == path }):
            if statements.contains(where: { $0.kind == header }) { throw refuse("this table is defined twice") }
        case .listOfTables(let path) where skin.contains(where: { $0.table.starts(with: path) }):
            throw refuse("[[\(path.joined(separator: "."))]] is a list, not a table")
        default:
            break
        }
    }

    /// `desktop.x = 1` and `desktop = { … }` define a table that must not get a header.
    private static func check(_ table: [String], _ key: [String], _ refuse: (String) -> Unsupported) throws {
        for (path, _) in skin {
            let definesInline = path.starts(with: table + key)
            let definesByDots = key.indices.dropFirst().contains { table + key[..<$0] == path }
            if definesInline || definesByDots {
                throw refuse("\(path.joined(separator: ".")) is not written as a [table]")
            }
        }
    }

    /// Just enough TOML to tell names, values, and comments apart.
    private struct Scanner {
        private var characters: [Unicode.Scalar]
        private var position = 0
        private var depth = 0
        /// The closing quotes of a string that goes on in the next line.
        private var openQuotes: [Unicode.Scalar]?

        init(_ line: String) { characters = Array(line.unicodeScalars) }

        mutating func append(_ text: String) { characters += Array(text.unicodeScalars) }

        var peek: Unicode.Scalar? { position < characters.count ? characters[position] : nil }
        var isAtEnd: Bool { peek == nil }
        var taken: String { String(String.UnicodeScalarView(characters[..<position])) }
        var rest: String { String(String.UnicodeScalarView(characters[position...])) }
        var isCommentOrEnd: Bool {
            guard let next = characters[position...].first(where: { !Self.isSpace($0) }) else { return true }
            return next == "#"
        }

        private static func isSpace(_ character: Unicode.Scalar) -> Bool { " \t\r".unicodeScalars.contains(character) }

        mutating func skipSpace() {
            while let next = peek, Self.isSpace(next) { position += 1 }
        }

        mutating func take(_ character: Unicode.Scalar) -> Bool {
            skipSpace()
            guard peek == character else { return false }
            position += 1
            return true
        }

        private func starts(with text: [Unicode.Scalar]) -> Bool { characters[position...].starts(with: text) }

        /// a.b."c d"
        mutating func path() -> [String]? {
            var path: [String] = []
            repeat {
                skipSpace()
                guard let first = peek else { return nil }
                var part = String.UnicodeScalarView()
                if first == "\"" || first == "'" {
                    position += 1
                    while let next = peek, next != first {
                        part.append(next)
                        position += 1
                        guard next == "\\", first == "\"" else { continue }
                        // Written as \u0064, "desktop" would go unnoticed.
                        guard let escaped = peek, escaped != "u", escaped != "U", escaped != "x" else { return nil }
                        part.append(escaped)
                        position += 1
                    }
                    guard peek == first else { return nil }
                    position += 1
                } else {
                    while let next = peek, next.isASCII, next.properties.isAlphabetic || ("0"..."9").contains(next)
                        || next == "_" || next == "-" {
                        part.append(next)
                        position += 1
                    }
                    guard !part.isEmpty else { return nil }
                }
                path.append(String(part))
            } while take(".")
            return path
        }

        /// Moves behind a value. False if it goes on in the next line, which the caller
        /// then appends. Everything before that line is done by then.
        mutating func takeValue(_ refuse: (String) -> Unsupported) throws -> Bool {
            var end = position
            while let next = peek {
                if let quotes = openQuotes {
                    if starts(with: quotes) {
                        position += 3
                        // Two more quotes may belong to the text itself.
                        for _ in 0..<2 where peek == quotes[0] { position += 1 }
                        openQuotes = nil
                    } else {
                        position += next == "\\" && quotes[0] == "\"" ? 2 : 1
                    }
                } else if next == "\"" || next == "'" {
                    let quotes = [next, next, next]
                    if starts(with: quotes) {
                        position += 3
                        openQuotes = quotes
                        continue
                    }
                    position += 1
                    while let inside = peek, inside != next { position += inside == "\\" && next == "\"" ? 2 : 1 }
                    guard peek == next else { throw refuse("this text never ends") }
                    position += 1
                } else if next == "#" {
                    break
                } else {
                    if next == "[" || next == "{" { depth += 1 }
                    if next == "]" || next == "}" { depth -= 1 }
                    guard depth >= 0 else { throw refuse("a bracket too many") }
                    position += 1
                    if Self.isSpace(next) || next == "\n" { continue }
                }
                end = min(position, characters.count)
            }
            guard openQuotes == nil, depth == 0 else {
                position = characters.count
                return false
            }
            position = end
            return true
        }
    }
}

#if !PET_TESTING
@main
enum ApplyCodexSkin {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard [2, 3].contains(arguments.count), ["install", "remove"].contains(arguments[0]) else {
            fail("Usage: apply_codex_skin.swift install|remove <config.toml> [<backup.toml>]", 2)
        }
        // A link into somebody's dotfiles has to stay a link.
        let config = URL(fileURLWithPath: arguments[1]).resolvingSymlinksInPath()
        do {
            let source = try String(contentsOf: config, encoding: .utf8)
            let backup = try arguments.dropFirst(2).first.map { try String(contentsOfFile: $0, encoding: .utf8) }
            // An installed skin goes first, so that nothing of an older version stays.
            var updated = try CodexSkinConfig.restore(source, from: backup)
            if arguments[0] == "install" { updated = try CodexSkinConfig.apply(to: updated) }
            if updated != source { try replace(config.path, with: updated) }
        } catch {
            fail("The config was not changed. \(error.localizedDescription)")
        }
    }

    private static func fail(_ message: String, _ code: Int32 = 1) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(code)
    }

    /// The new file is private from the start and takes the place of the old one in one
    /// step, so that Codex never reads half a config.
    private static func replace(_ path: String, with text: String) throws {
        let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int ?? 0o600
        let draft = "\(path).rouyu-\(ProcessInfo.processInfo.processIdentifier)"
        let descriptor = open(draft, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        do {
            let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try file.write(contentsOf: Data(text.utf8))
            try file.synchronize()
            guard fchmod(descriptor, mode_t(permissions)) == 0, rename(draft, path) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            unlink(draft)
            throw error
        }
    }
}
#endif
