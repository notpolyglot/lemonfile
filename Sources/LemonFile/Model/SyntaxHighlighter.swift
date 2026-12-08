import AppKit

/// Lightweight syntax highlighting for the gallery text editor.
///
/// Each language is a list of token rules (regex + colour). They're combined
/// into one alternation and scanned left to right, so the earliest token wins:
/// a `//` inside a string stays part of the string, a `"` inside a comment
/// stays part of the comment. Colours are dynamic (Xcode-like, light/dark).
struct SyntaxHighlighter {
    enum Token {
        case keyword, type, string, number, comment, function, key, punctuation, tag, attribute, heading, emphasis, code, link, meta
    }

    let language: String
    private let regex: NSRegularExpression?
    private let tokens: [Token]

    /// Files larger than this are shown without highlighting (keeps typing smooth).
    static let maxLength = 400_000

    /// nil when the file type has no highlighting (plain text, CSV…).
    init?(url: URL) {
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent.lowercased()
        guard let (lang, rules) = Self.rules(ext: ext, name: name) else { return nil }
        language = lang
        tokens = rules.map(\.1)
        let pattern = rules.map { "(\($0.0))" }.joined(separator: "|")
        regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    }

    // MARK: Highlighting

    static let baseFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let boldFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: baseFont, .foregroundColor: NSColor.textColor]
    }

    /// Re-colours the whole text storage. Attribute-only: no undo entries, no text changes.
    func highlight(_ storage: NSTextStorage) {
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(Self.baseAttributes, range: full)
        if storage.length <= Self.maxLength, let regex {
            let text = storage.string
            regex.enumerateMatches(in: text, range: full) { match, _, _ in
                guard let match else { return }
                for i in 0..<tokens.count {
                    let r = match.range(at: i + 1)
                    if r.location != NSNotFound {
                        apply(tokens[i], to: storage, range: r)
                        break
                    }
                }
            }
        }
        storage.endEditing()
    }

    private func apply(_ token: Token, to storage: NSTextStorage, range: NSRange) {
        storage.addAttribute(.foregroundColor, value: Self.color(token), range: range)
        if token == .heading || token == .emphasis || (token == .keyword && language == "markdown") {
            storage.addAttribute(.font, value: Self.boldFont, range: range)
        }
    }

    // MARK: Colours (dynamic light/dark, Xcode-inspired)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }

    static func color(_ token: Token) -> NSColor {
        switch token {
        case .keyword, .tag: dynamic(0xAD3DA4, 0xFC5FA3)
        case .type: dynamic(0x0B4F79, 0x5DD8FF)
        case .string: dynamic(0xC41A16, 0xFC6A5D)
        case .number: dynamic(0x1C00CF, 0xD0BF69)
        case .comment: dynamic(0x5D6C79, 0x7F8C98)
        case .function, .attribute: dynamic(0x326D74, 0x67B7A4)
        case .key: dynamic(0x0F68A0, 0x41A1C0)
        case .punctuation: dynamic(0x6C6C6C, 0x9A9A9A)
        case .heading: dynamic(0xAD3DA4, 0xFC5FA3)
        case .emphasis: NSColor.textColor
        case .code: dynamic(0xC41A16, 0xFC6A5D)
        case .link: dynamic(0x0F68A0, 0x6699FF)
        case .meta: dynamic(0x643820, 0xFD8F3F)
        }
    }

    // MARK: Language rules

    private static let num = #"\b(?:0x[0-9a-fA-F_]+|\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#
    private static let dq = #""(?:\\.|[^"\\\n])*""#
    private static let sq = #"'(?:\\.|[^'\\\n])*'"#
    private static let bt = #"`(?:\\.|[^`\\])*`"#
    private static let lineSlash = #"//[^\n]*"#
    private static let block = #"/\*[\s\S]*?(?:\*/|$)"#
    private static let hash = #"#[^\n]*"#
    private static let typeName = #"\b[A-Z][A-Za-z0-9_]*\b"#
    private static let call = #"\b[a-z_][A-Za-z0-9_]*(?=\()"#

    private static func words(_ list: String) -> String {
        "\\b(?:" + list.split(separator: " ").joined(separator: "|") + ")\\b"
    }

    private static func cLike(_ keywords: String, comments: [String] = [lineSlash, block],
                              strings: [String] = [dq, sq]) -> [(String, Token)] {
        comments.map { ($0, .comment) } + strings.map { ($0, .string) } + [
            (#"(?<![\w$])@[A-Za-z_]\w*|^\s*#\s*\w+"#, .meta),
            (words(keywords), .keyword),
            (num, .number),
            (typeName, .type),
            (call, .function),
        ]
    }

    private static func rules(ext: String, name: String) -> (String, [(String, Token)])? {
        switch ext {
        case "json", "jsonc", "geojson", "webmanifest":
            return ("json", [
                (lineSlash, .comment), (block, .comment),
                (dq + #"(?=\s*:)"#, .key),
                (dq, .string),
                (words("true false null"), .keyword),
                (#"-?"# + num, .number),
                (#"[{}\[\],:]"#, .punctuation),
            ])
        case "md", "markdown", "mdown", "mkd":
            return ("markdown", [
                (#"^```[\s\S]*?(?:^```|\z)"#, .code),
                (#"^#{1,6}[ \t][^\n]*"#, .heading),
                (#"`[^`\n]+`"#, .code),
                (#"\*\*[^*\n]+\*\*|__[^_\n]+__"#, .emphasis),
                (#"(?<![\w*])\*[^*\n]+\*(?!\*)|(?<![\w_])_[^_\n]+_(?!_)"#, .function),
                (#"!?\[[^\]\n]*\]\([^)\n]*\)|<https?://[^>\s]+>"#, .link),
                (#"^\s*(?:[-*+]|\d+[.)])(?=\s)"#, .keyword),
                (#"^>[^\n]*"#, .comment),
                (#"^(?:-{3,}|\*{3,}|_{3,})\s*$"#, .punctuation),
            ])
        case "yaml", "yml":
            return ("yaml", [
                (hash, .comment),
                (#"^\s*-?\s*[A-Za-z0-9_.\-/"' ]+(?=\s*:(?:\s|$))"#, .key),
                (dq, .string), (sq, .string),
                (words("true false yes no null on off"), .keyword),
                (num, .number),
                (#"^---|^\.\.\.|[&*][A-Za-z0-9_-]+"#, .meta),
            ])
        case "toml", "ini", "cfg", "conf", "env", "properties", "editorconfig", "gitconfig":
            return ("ini", [
                (#"[#;][^\n]*"#, .comment),
                (#"^\s*\[[^\]\n]+\]"#, .type),
                (#"^\s*[A-Za-z0-9_.\-]+(?=\s*=)"#, .key),
                (#""""[\s\S]*?""""#, .string), (dq, .string), (sq, .string),
                (words("true false"), .keyword),
                (num, .number),
            ])
        case "html", "htm", "xml", "plist", "svg", "xhtml", "vue", "svelte":
            return ("markup", [
                (#"<!--[\s\S]*?(?:-->|$)"#, .comment),
                (#"<!\[CDATA\[[\s\S]*?\]\]>|<![A-Za-z][^>]*>|<\?[\s\S]*?\?>"#, .meta),
                (dq, .string), (sq, .string),
                (#"</?[A-Za-z][\w:.-]*|/?>"#, .tag),
                (#"\b[A-Za-z_:][\w:.-]*(?=\s*=)"#, .attribute),
                (#"&[A-Za-z0-9#]+;"#, .number),
            ])
        case "css", "scss", "less":
            return ("css", [
                (block, .comment), (lineSlash, .comment),
                (dq, .string), (sq, .string),
                (#"@[\w-]+"#, .keyword),
                (#"#[0-9a-fA-F]{3,8}\b|-?\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg|fr)?\b"#, .number),
                (#"[\w-]+(?=\s*:[^;{}]*;)"#, .attribute),
                (#"[.#][A-Za-z_-][\w-]*|::?[\w-]+"#, .type),
                (#"\b[\w-]+(?=\()"#, .function),
            ])
        case "swift":
            return ("swift", cLike("""
                actor any as associatedtype async await break case catch class continue default defer deinit do \
                else enum extension fallthrough false fileprivate final for func guard if import in init inout \
                internal is let lazy nil nonisolated open operator override private protocol public repeat \
                required rethrows return self Self some static struct subscript super switch throw throws true \
                try typealias var weak where while mutating unowned get set willSet didSet
                """, strings: [#""""[\s\S]*?""""#, dq]))
        case "rs":
            return ("rust", cLike("""
                as async await break const continue crate dyn else enum extern false fn for if impl in let loop \
                match mod move mut pub ref return self Self static struct super trait true type unsafe use where \
                while macro_rules
                """, strings: [dq]) + [(#"\b[a-z_]+!"#, .meta)])
        case "js", "mjs", "cjs", "jsx", "ts", "tsx", "mts":
            return ("javascript", cLike("""
                async await break case catch class const continue debugger default delete do else export extends \
                false finally for from function if import in instanceof let new null of return static super switch \
                this throw true try typeof undefined var void while yield interface type enum implements private \
                public protected readonly as declare namespace abstract keyof
                """, strings: [dq, sq, bt]))
        case "py", "pyw", "pyi":
            return ("python", cLike("""
                and as assert async await break class continue def del elif else except False finally for from \
                global if import in is lambda None nonlocal not or pass raise return True try while with yield \
                match case self
                """, comments: [hash], strings: [#"(?:[rbfu]{0,2})(?:"""[\s\S]*?"""|'''[\s\S]*?''')"#, dq, sq]))
        case "go":
            return ("go", cLike("""
                break case chan const continue default defer else fallthrough for func go goto if import interface \
                map package range return select struct switch type var true false nil iota
                """, strings: [dq, bt, sq]))
        case "c", "h", "cpp", "cc", "cxx", "hpp", "hh", "m", "mm":
            return ("c", cLike("""
                auto break case char const continue default do double else enum extern float for goto if inline int \
                long register return short signed sizeof static struct switch typedef union unsigned void volatile \
                while bool true false nullptr class namespace template typename public private protected virtual \
                override new delete this using try catch throw NULL nil YES NO self id
                """))
        case "java", "kt", "kts", "scala", "cs", "dart":
            return ("java", cLike("""
                abstract as break case catch class const continue default do else enum extends false final finally \
                for fun if implements import in interface is new null object override package private protected \
                public return sealed static super switch this throw true try val var void when while data suspend \
                async await namespace using
                """))
        case "sh", "bash", "zsh", "fish", "command":
            return ("shell", [
                (hash, .comment),
                (dq, .string), (sq, .string),
                (#"\$\{[^}\n]*\}|\$[A-Za-z_][A-Za-z0-9_]*|\$[0-9@#?*!$-]"#, .attribute),
                (words("if then else elif fi for in do done while until case esac function return local export set unset exit source"), .keyword),
                (#"^\s*[A-Za-z_][A-Za-z0-9_]*(?==)"#, .key),
                (num, .number),
            ])
        case "sql":
            return ("sql", [
                (#"--[^\n]*"#, .comment), (block, .comment),
                (sq, .string), (dq, .string),
                (#"(?i)\b(?:select|from|where|and|or|not|insert|into|values|update|set|delete|create|table|drop|alter|join|left|right|inner|outer|on|group|by|order|having|limit|offset|as|distinct|union|all|null|is|in|like|primary|key|foreign|references|index|default|case|when|then|else|end|exists|between|asc|desc|with)\b"#, .keyword),
                (num, .number),
                (call, .function),
            ])
        case "rb", "php", "lua", "pl", "r":
            return ("script", cLike("""
                and begin break case class def do else elsif end ensure false for function if in local module next \
                nil not or repeat require rescue return self then true unless until when while yield echo foreach \
                public private protected static new null use namespace
                """, comments: [hash, lineSlash, block, #"--[^\n]*"#]))
        default:
            switch name {
            case ".gitignore", ".dockerignore", ".npmignore":
                return ("ignore", [(hash, .comment), (#"^!"#, .keyword)])
            case "dockerfile", "makefile":
                return ("build", [(hash, .comment), (dq, .string), (sq, .string),
                                  (#"(?i)^\s*[A-Z]+\b"#, .keyword), (#"\$\(?[A-Za-z_][A-Za-z0-9_]*\)?"#, .attribute)])
            default:
                return nil
            }
        }
    }
}
