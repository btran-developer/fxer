/// What a highlighter needs to know about a language, which for a preview is not much.
public struct Language: Sendable, Equatable {
    struct Quote: Sendable, Equatable {
        let open: String
        let close: String
        var spansLines = false
        var escapes = true
    }

    public let name: String
    var line: [String] = []
    var block: (open: String, close: String)?
    var quotes: [Quote] = [Quote(open: "\"", close: "\""), Quote(open: "'", close: "'")]
    var words: Set<String> = []
    var ignoresCase = false
    /// `name: value`, `name = value`
    var keyEnds: [Character] = []
    /// `$name`
    var hasVariables = false
    /// `@main`, `#if`
    var signs: [Character] = []
    var isMarkup = false
    /// In shells `#` begins a comment only at the start of a word.
    var commentNeedsSpace = false

    public static func == (a: Language, b: Language) -> Bool { a.name == b.name }

    public static let plain = Language(name: "Text", quotes: [])

    public static func of(fileName: String) -> Language {
        let name = fileName.lowercased()
        if let known = byName[name] { return known }
        if name.hasPrefix(".env") { return config }
        if name.hasPrefix("dockerfile") { return docker }
        guard let dot = name.lastIndex(of: ".") else { return plain }
        return byExtension[String(name[name.index(after: dot)...])] ?? plain
    }

    /// As it stands after the marks of a code block, such as `ts` or `TypeScript`.
    public static func named(_ name: String) -> Language {
        let name = name.lowercased()
        return byExtension[name] ?? byName[name] ?? byExtension.values.first { $0.name.lowercased() == name } ?? plain
    }

    private static func words(_ text: String) -> Set<String> { Set(text.split(whereSeparator: \.isWhitespace).map(String.init)) }
    private static let c: (String, String) = ("/*", "*/")
    private static let text = Quote(open: "\"", close: "\"")
    private static let single = Quote(open: "'", close: "'")
    private static let backtick = Quote(open: "`", close: "`", spansLines: true)
    private static let tripled = Quote(open: "\"\"\"", close: "\"\"\"", spansLines: true)

    private static let swift = Language(name: "Swift", line: ["//"], block: c, quotes: [tripled, text], words: words("""
        actor any as associatedtype async await borrowing break case catch class consuming continue convenience default defer deinit didSet do else enum extension \
        fallthrough false fileprivate final for func get guard if import in indirect infix init inout internal is isolated lazy let mutating nil nonisolated \
        nonmutating open operator optional override package postfix precedencegroup prefix private protocol public repeat required rethrows return self Self set \
        some static struct subscript super switch throw throws true try typealias unowned var weak where while willSet
        """), signs: ["@", "#"])
    private static let script = """
        abstract as async await break case catch class const continue debugger declare default delete do else enum export extends false finally for from function \
        get if implements import in infer instanceof interface keyof let namespace new null of override private protected public readonly return satisfies set \
        static super switch this throw true try type typeof undefined var void while with yield
        """
    private static let javaScript = Language(name: "JavaScript", line: ["//"], block: c, quotes: [text, single, backtick], words: words(script), signs: ["@"])
    private static let typeScript = Language(name: "TypeScript", line: ["//"], block: c, quotes: [text, single, backtick],
                                             words: words(script + " any bigint boolean never number object string symbol unknown"), signs: ["@"])
    private static let rust = Language(name: "Rust", line: ["//"], block: c, quotes: [Quote(open: "\"", close: "\"", spansLines: true)], words: words("""
        as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct \
        super trait true type union unsafe use where while bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize
        """), signs: ["#"])
    private static let go = Language(name: "Go", line: ["//"], block: c, quotes: [text, single, Quote(open: "`", close: "`", spansLines: true, escapes: false)], words: words("""
        any bool break byte case chan const continue default defer else error fallthrough false float32 float64 for func go goto if import int int8 int16 int32 \
        int64 interface iota map nil package range return rune select string struct switch true type uint uint8 uint16 uint32 uint64 uintptr var
        """))
    private static let python = Language(name: "Python", line: ["#"], quotes: [tripled, Quote(open: "'''", close: "'''", spansLines: true), text, single], words: words("""
        and as assert async await break case class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not \
        or pass raise return self True try while with yield
        """), signs: ["@"])
    private static let ruby = Language(name: "Ruby", line: ["#"], words: words("""
        alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then \
        true undef unless until when while yield require require_relative attr_accessor attr_reader attr_writer private protected public
        """), signs: ["@", ":"], commentNeedsSpace: true)
    private static func curly(_ name: String, _ extra: String, signs: [Character] = ["@", "#"]) -> Language {
        Language(name: name, line: ["//"], block: c, quotes: [tripled, text, single], words: words("""
            abstract auto bool boolean break byte case catch char class const continue default do double else enum extends extern false final finally float for goto \
            if implements import inline instanceof int interface long namespace new null operator override package private protected public return short signed \
            sizeof static struct super switch template this throw throws true try typedef typename union unsigned using var virtual void volatile while \(extra)
            """), signs: signs)
    }
    private static let cLike = curly("C", "constexpr explicit friend nullptr noexcept restrict size_t")
    private static let java = curly("Java", "record sealed permits synchronized transient yield", signs: ["@"])
    private static let kotlin = curly("Kotlin", "as companion data fun in init internal is it lateinit object open out sealed suspend typealias val when", signs: ["@"])
    private static let cSharp = curly("C#", "as async await base decimal delegate event foreach get in init internal is lock object out params partial readonly record ref sealed set string value where yield")
    private static let php = curly("PHP", "array as echo elseif fn foreach function global isset match require require_once trait use yield", signs: ["#"])
    private static let shell = Language(name: "Shell", line: ["#"], quotes: [Quote(open: "\"", close: "\"", spansLines: true), Quote(open: "'", close: "'", spansLines: true, escapes: false)], words: words("""
        alias break case cd continue do done echo elif else esac eval exec exit export false fi for function if in local printf readonly return set shift source then \
        trap true unset until while
        """), hasVariables: true, commentNeedsSpace: true)
    private static let json = Language(name: "JSON", line: ["//"], block: c, quotes: [text], words: ["true", "false", "null"], keyEnds: [":"])
    private static let yaml = Language(name: "YAML", line: ["#"], words: words("true false null yes no on off"), keyEnds: [":"], commentNeedsSpace: true)
    private static let config = Language(name: "Configuration", line: ["#", ";"], quotes: [tripled, text, single], words: words("true false"), keyEnds: ["="], commentNeedsSpace: true)
    private static let css = Language(name: "CSS", line: [], block: c, keyEnds: [":"], signs: ["@", "#", "."])
    private static let scss = Language(name: "SCSS", line: ["//"], block: c, keyEnds: [":"], hasVariables: true, signs: ["@", "#", "."])
    private static let sql = Language(name: "SQL", line: ["--"], block: c, words: words("""
        add all alter and as asc between by case check column constraint create cross default delete desc distinct drop else end exists foreign from full group having \
        if in index inner insert into is join key left like limit not null offset on or order outer primary references returning right select set table then \
        union unique update values view when where with
        """), ignoresCase: true)
    private static let make = Language(name: "Makefile", line: ["#"], words: words("define else endef endif export ifdef ifeq ifndef ifneq include override"), keyEnds: [":", "="], hasVariables: true)
    private static let docker = Language(name: "Dockerfile", line: ["#"], words: words("""
        FROM RUN CMD LABEL EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD STOPSIGNAL HEALTHCHECK SHELL AS
        """), hasVariables: true, commentNeedsSpace: true)
    private static let lua = Language(name: "Lua", line: ["--"], words: words("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"))
    private static let markup = Language(name: "HTML", block: ("<!--", "-->"), isMarkup: true)
    private static let xml = Language(name: "XML", block: ("<!--", "-->"), isMarkup: true)
    static let markdown = Language(name: "Markdown", quotes: [Quote(open: "`", close: "`", escapes: false)])

    static var extensions: some Sequence<String> { byExtension.keys }

    private static let byExtension: [String: Language] = {
        var table: [String: Language] = [:]
        for (language, extensions) in [
            (swift, "swift"), (javaScript, "js mjs cjs jsx"), (typeScript, "ts tsx mts cts vue svelte astro"), (rust, "rs"), (go, "go"), (python, "py pyi"),
            (ruby, "rb rake gemspec podspec"), (cLike, "c h cc cpp cxx hpp hh m mm metal glsl"), (java, "java groovy gradle"), (kotlin, "kt kts"), (cSharp, "cs"), (php, "php"),
            (shell, "sh bash zsh fish command"), (json, "json jsonc json5 webmanifest geojson"), (yaml, "yml yaml"), (config, "toml ini cfg conf properties env editorconfig lock tf hcl"),
            (css, "css"), (scss, "scss sass less"), (sql, "sql"), (lua, "lua"), (markup, "html htm"), (xml, "xml plist xsd xsl entitlements storyboard xib csproj fsproj props"),
            (markdown, "md markdown mdx"), (make, "mk"), (plain, "txt text log csv tsv patch diff rst tex"),
        ] {
            for name in extensions.split(separator: " ") { table[String(name)] = language }
        }
        return table
    }()

    private static let byName: [String: Language] = [
        "makefile": make, "gnumakefile": make, "justfile": make, "gemfile": ruby, "rakefile": ruby, "podfile": ruby, "containerfile": docker, "jenkinsfile": java,
        ".gitignore": config, ".gitattributes": config, ".dockerignore": config, ".npmrc": config, ".gitconfig": config, ".gitmodules": config,
        ".zshrc": shell, ".zprofile": shell, ".bashrc": shell, ".bash_profile": shell, ".profile": shell, ".prettierrc": json, ".eslintrc": json,
    ]
}
