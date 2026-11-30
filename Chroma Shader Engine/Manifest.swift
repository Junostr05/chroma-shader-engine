import Foundation

struct ManifestError: Error, CustomStringConvertible {
    var description: String
    init(_ message: String) { description = message }
}

/// A shader's manifest (contract 1), checked against the contract's rules when it is parsed.
struct ShaderManifest {
    static let maxBytes = 16384
    static let knownUses: Set<String> = [
        "clip", "tilt", "previous", "text", "lyrics", "device", "params32", "touch", "layout", "state", "smooth",
        "texts", "choice", "disc", "logo", "photo", "mips", "phase",
    ]
    static let knownLibs: Set<String> = ["hash", "noise", "sdf", "color", "ease", "digits"]
    static let textPlaceholders: Set<String> = [
        "title", "artist", "album", "context", "elapsed", "remaining", "duration", "progress", "bpm", "key",
        "lyricLine", "nextLyricLine", "time", "date",
    ]

    var contract = 1
    var kind = ShaderKind.player
    /// A tab bar shader's functions, as listed; how far above the bar's top it draws (points); frames a second while
    /// nothing plays.
    var layers: [BarLayer] = []
    var overflow = 24
    var idle = 0
    var name: String
    var description: String?
    var fps = 60
    var scale = 0.6
    var uses: [String] = []
    var needsLyrics = false
    /// Each pinned to its version: "noise" is stored as "noise@1".
    var libs: [String] = []
    var texts: [Text] = []
    var params: [Param] = []

    struct Text {
        var id: String
        var template: String
        var font: String
        var size: Double
        var weight: String
        var maxWidth: Double?
    }

    struct Param {
        enum Kind: String { case float, toggle, choice, color }
        var id: String
        var label: String
        var type: Kind
        var min: Double?
        var max: Double?
        var step: Double?
        var group: String?
        var options: [String] = []
        var defaultValue: DefaultValue?
    }

    /// A param default is a number, a boolean or a string (a colour, or an option's label).
    enum DefaultValue {
        case number(Double), bool(Bool), text(String)
    }

    init(name: String) { self.name = name }

    var usesParams32: Bool { uses.contains("params32") }

    /// What a tab bar manifest can't list: the bar has no room for them.
    static let refusedInBar = ["clip", "text", "texts", "lyrics", "disc", "logo", "photo"]

    /// The bridge's description of the manifest: one line per param, lib and use that changes the module.
    var bridgeConfig: String { bridgeConfig(entry: nil) }

    /// For a tab bar shader, `entry` is the layer this compile draws (the first listed one without it).
    func bridgeConfig(entry: BarLayer?) -> String {
        var lines = params.map { "param|\($0.id)|\($0.type.rawValue)" }
        lines += libs.map { "lib|\($0)" }
        if uses.contains("state") { lines.append("use|state") }
        if usesParams32 { lines.append("use|params32") }
        if uses.contains("lyrics") { lines.append("use|lyrics") }
        lines += texts.map { "label|\($0.id)" }
        if kind == .bar {
            lines.append("kind|bar")
            lines += layers.map { "layer|\($0.rawValue)" }
            if let e = entry ?? layers.first { lines.append("entry|\(e.rawValue)") }
        }
        if ShaderConverter.current == .spirvCross { lines.append("converter|spirvcross") }
        return lines.joined(separator: "\n")
    }

    /// Switches on what the shader's source asks for: the `uses` and libraries a Chroma shader needs run with whatever
    /// manifest it came with. Returns what was added.
    mutating func addInferred(from source: String) -> [String] {
        guard let raw = source.withCString({ chroma_infer($0) }) else { return [] }
        defer { chroma_string_free(raw) }
        var added: [String] = []
        for line in String(cString: raw).split(separator: "\n") {
            let p = line.split(separator: "|").map(String.init)
            guard p.count == 2 else { continue }
            if p[0] == "use", !uses.contains(p[1]), kind != .bar || !Self.refusedInBar.contains(p[1]) {
                uses.append(p[1]); added.append(p[1])
            } else if p[0] == "lib", !libs.contains(where: { $0.hasPrefix(p[1] + "@") }) {
                libs.append("\(p[1])@1"); added.append(p[1])
            }
        }
        return added
    }

    /// Params the shader reads as `params.xyz` that the manifest does not declare are added as sliders from 0 to 1, so the
    /// shader runs; the manifest still says what a param really is (a colour, a choice, another range). Returns their ids.
    mutating func addMissingParams(from source: String) -> [String] {
        let code = source.split(separator: "\n", omittingEmptySubsequences: false).map { line -> Substring in
            if let r = line.range(of: "//") { return line[..<r.lowerBound] }
            return line
        }.joined(separator: "\n")
        guard let re = try? NSRegularExpression(pattern: #"\bparams\.([a-z][A-Za-z0-9]*)"#) else { return [] }
        var added: [String] = []
        var slots = params.reduce(0) { $0 + ($1.type == .color ? 3 : 1) }
        let limit = usesParams32 ? 32 : 16
        let ns = code as NSString
        for m in re.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
            let id = ns.substring(with: m.range(at: 1))
            guard !params.contains(where: { $0.id == id }), slots < limit else { continue }
            var p = Param(id: id, label: String(id.prefix(32)).capitalized, type: .float)
            p.min = 0; p.max = 1; p.defaultValue = .number(0.5)
            params.append(p)
            added.append(id)
            slots += 1
        }
        return added
    }

    // MARK: parsing

    static func parse(_ json: String) throws -> ShaderManifest {
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: Data(json.utf8)) }
        catch { throw ManifestError("not valid JSON: \((error as NSError).localizedDescription)") }
        // The limit counts the manifest the way Postgres prints jsonb (no layout, ": " and ", " between things), so
        // indentation and line breaks in the file do not count.
        let size = jsonbText(object).utf8.count
        guard size <= maxBytes else { throw ManifestError("the manifest is \(size) bytes as stored; the limit is \(maxBytes)") }
        guard let top = object as? [String: Any] else { throw ManifestError("the manifest must be a JSON object") }
        try checkKeys(top, allowed: ["contract", "name", "description", "fps", "scale", "uses", "needsLyrics", "libs", "texts", "params", "kind", "layers", "overflow", "idle"], in: "the manifest")

        guard let contract = int(top["contract"]), contract == 1 else { throw ManifestError("contract must be 1") }
        let name = try string(top, "name", in: "the manifest", length: 1...40)
        var m = ShaderManifest(name: name)
        m.contract = contract
        if top["description"] != nil { m.description = try string(top, "description", in: "the manifest", length: 0...200) }
        if let v = top["kind"] {
            guard (v as? String) == "bar" else { throw ManifestError("kind must be \"bar\" (or left out for a player shader)") }
            m.kind = .bar
            m.scale = 0.5
        }
        if let v = top["fps"] {
            guard let f = int(v), [30, 60, 120].contains(f) else { throw ManifestError("fps must be 30, 60 or 120") }
            m.fps = f
        }
        if let v = top["scale"] {
            guard let s = double(v), (0.25...1).contains(s) else { throw ManifestError("scale must be 0.25 to 1") }
            m.scale = s
        }
        if let v = top["uses"] {
            guard let list = v as? [String] else { throw ManifestError("uses must be a list of strings") }
            for u in list where !knownUses.contains(u) { throw ManifestError("unknown use `\(u)`") }
            guard Set(list).count == list.count else { throw ManifestError("uses lists something twice") }
            m.uses = list
        }
        if let v = top["needsLyrics"] {
            guard let b = bool(v) else { throw ManifestError("needsLyrics must be true or false") }
            m.needsLyrics = b
        }
        if let v = top["libs"] {
            guard let list = v as? [String] else { throw ManifestError("libs must be a list of strings") }
            var seen = Set<String>()
            for entry in list {
                let parts = entry.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
                guard parts.count <= 2, knownLibs.contains(parts[0]) else { throw ManifestError("unknown library `\(entry)`") }
                if parts.count == 2 && parts[1] != "1" { throw ManifestError("library `\(parts[0])` has no version `\(parts[1])`") }
                guard seen.insert(parts[0]).inserted else { throw ManifestError("library `\(parts[0])` is listed twice") }
                m.libs.append("\(parts[0])@1")
            }
        }
        if let v = top["texts"] {
            guard let list = v as? [[String: Any]] else { throw ManifestError("texts must be a list of objects") }
            guard list.count <= 8 else { throw ManifestError("at most 8 texts") }
            var ids = Set<String>()
            for t in list {
                let text = try parseText(t)
                guard ids.insert(text.id).inserted else { throw ManifestError("text id `\(text.id)` is used twice") }
                m.texts.append(text)
            }
        }
        if m.texts.isEmpty != !m.uses.contains("texts") {
            throw ManifestError(m.texts.isEmpty ? "\"texts\" is in uses but the manifest has no texts"
                                                : "texts need \"texts\" in uses")
        }
        if let v = top["params"] {
            guard let list = v as? [[String: Any]] else { throw ManifestError("params must be a list of objects") }
            var ids = Set<String>()
            var slots = 0
            for p in list {
                let param = try parseParam(p)
                guard ids.insert(param.id).inserted else { throw ManifestError("param id `\(param.id)` is used twice") }
                slots += param.type == .color ? 3 : 1
                m.params.append(param)
            }
            let limit = m.usesParams32 ? 32 : 16
            if slots > limit {
                throw ManifestError("the params need \(slots) slots; there are \(limit)" + (m.usesParams32 ? "" : " (32 with \"params32\")"))
            }
            if m.params.contains(where: { $0.type == .choice }) && !m.uses.contains("choice") { m.uses.append("choice") }
        }
        try checkKind(&m, top)
        return m
    }

    /// The rules that differ between the kinds (C8 of the contract).
    private static func checkKind(_ m: inout ShaderManifest, _ top: [String: Any]) throws {
        guard m.kind == .bar else {
            for key in ["layers", "overflow", "idle"] where top[key] != nil {
                throw ManifestError("\(key) is only for a tab bar shader (\"kind\": \"bar\")")
            }
            return
        }
        if let refused = refusedInBar.first(where: { m.uses.contains($0) }) {
            throw ManifestError("a tab bar shader can't use \"\(refused)\": the bar has no room for it")
        }
        if top["texts"] != nil { throw ManifestError("a tab bar shader can't have texts: the bar has no room for them") }
        if top["needsLyrics"] != nil { throw ManifestError("a tab bar shader can't set needsLyrics: it has no lyrics") }
        if m.fps == 120 { throw ManifestError("a tab bar shader's fps is 30 or 60") }
        guard let list = top["layers"] as? [String], (1...3).contains(list.count), Set(list).count == list.count,
              list.allSatisfy({ BarLayer(rawValue: $0) != nil }) else {
            throw ManifestError("layers lists 1 to 3 of \"behind\", \"glass\", \"front\", each once")
        }
        m.layers = BarLayer.allCases.filter { list.contains($0.rawValue) }
        if let v = top["overflow"] {
            guard let o = int(v), (0...120).contains(o) else { throw ManifestError("overflow must be whole points from 0 to 120") }
            m.overflow = o
        }
        if let v = top["idle"] {
            guard let i = int(v), [0, 10, 30].contains(i) else { throw ManifestError("idle must be 0, 10 or 30") }
            m.idle = i
        }
        if !m.uses.contains("layout") { m.uses.append("layout") }      // a bar shader always has the elements
    }

    private static func parseText(_ t: [String: Any]) throws -> Text {
        try checkKeys(t, allowed: ["id", "template", "font", "size", "weight", "maxWidth"], in: "a text")
        let id = try string(t, "id", in: "a text", length: 1...32)
        try checkId(id, in: "text")
        let template = try string(t, "template", in: "text `\(id)`", length: 1...200)
        try checkPlain(template, "template of text `\(id)`")
        try checkPlaceholders(template, id: id)
        var font = "system"
        if t["font"] != nil {
            font = try string(t, "font", in: "text `\(id)`", length: 1...64)
            let ok = font.unicodeScalars.enumerated().allSatisfy { i, c in
                let alnum = c.isASCII && (CharacterSet.alphanumerics.contains(c))
                return i == 0 ? alnum : (alnum || " ._&+-".unicodeScalars.contains(c))
            }
            guard ok else { throw ManifestError("font of text `\(id)`: letters, digits, spaces and . _ & + - only, starting with a letter or digit") }
        }
        var size = 17.0
        if let v = t["size"] {
            guard let s = double(v), (6...160).contains(s) else { throw ManifestError("size of text `\(id)` must be 6 to 160") }
            size = s
        }
        var weight = "regular"
        if let v = t["weight"] {
            if let n = int(v) {
                guard (100...900).contains(n) else { throw ManifestError("weight of text `\(id)` must be 100 to 900") }
                weight = String(n)
            } else if let s = v as? String,
                      ["ultralight", "thin", "light", "regular", "medium", "semibold", "bold", "heavy", "black"].contains(s) {
                weight = s
            } else {
                throw ManifestError("weight of text `\(id)` must be 100 to 900 or a weight name")
            }
        }
        var maxWidth: Double?
        if let v = t["maxWidth"] {
            guard let w = double(v), (10...2000).contains(w) else { throw ManifestError("maxWidth of text `\(id)` must be 10 to 2000") }
            maxWidth = w
        }
        return Text(id: id, template: template, font: font, size: size, weight: weight, maxWidth: maxWidth)
    }

    private static func parseParam(_ p: [String: Any]) throws -> Param {
        try checkKeys(p, allowed: ["id", "label", "type", "min", "max", "step", "group", "options", "default"], in: "a param")
        let id = try string(p, "id", in: "a param", length: 1...32)
        try checkId(id, in: "param")
        let where_ = "param `\(id)`"
        let label = try string(p, "label", in: where_, length: 1...32)
        guard let typeName = p["type"] as? String, let kind = Param.Kind(rawValue: typeName) else {
            throw ManifestError("\(where_): type must be float, toggle, choice or color")
        }
        var param = Param(id: id, label: label, type: kind)
        if p["group"] != nil { param.group = try string(p, "group", in: where_, length: 1...32) }

        if kind != .float {
            for k in ["min", "max", "step"] where p[k] != nil { throw ManifestError("\(where_): \(k) is only for float params") }
        }
        if kind != .choice, p["options"] != nil { throw ManifestError("\(where_): options is only for choice params") }

        switch kind {
        case .float:
            guard let lo = double(p["min"]), let hi = double(p["max"]), lo < hi else {
                throw ManifestError("\(where_): a float needs min and max, with min < max")
            }
            param.min = lo; param.max = hi
            if let s = p["step"] {
                guard let step = double(s), step > 0 else { throw ManifestError("\(where_): step must be above 0") }
                param.step = step
            }
            guard let d = p["default"], let n = double(d), n >= lo, n <= hi else {
                throw ManifestError("\(where_): default must be a number from min to max")
            }
            param.defaultValue = .number(n)
        case .toggle:
            guard let d = p["default"], let b = bool(d) else { throw ManifestError("\(where_): default must be true or false") }
            param.defaultValue = .bool(b)
        case .color:
            guard let d = p["default"] as? String, ParamControl.hex(d) != nil, d.hasPrefix("#"), d.count == 7 else {
                throw ManifestError("\(where_): default must be a colour like \"#rrggbb\"")
            }
            param.defaultValue = .text(d)
        case .choice:
            guard let options = p["options"] as? [String], (2...16).contains(options.count) else {
                throw ManifestError("\(where_): a choice needs 2 to 16 options")
            }
            guard Set(options).count == options.count else { throw ManifestError("\(where_): options must be distinct") }
            for o in options {
                guard (1...24).contains(o.count) else { throw ManifestError("\(where_): an option is 1 to 24 characters") }
                try checkPlain(o, "an option of \(where_)")
            }
            param.options = options
            if let d = p["default"] {
                if let i = int(d) {
                    guard (0..<options.count).contains(i) else { throw ManifestError("\(where_): default index is out of range") }
                    param.defaultValue = .number(Double(i))
                } else if let s = d as? String, options.contains(s) {
                    param.defaultValue = .text(s)
                } else {
                    throw ManifestError("\(where_): default must be an index or one of the options")
                }
            }
        }
        return param
    }

    // MARK: helpers

    /// The manifest as Postgres prints a jsonb value: `{"a": 1, "b": [1, 2]}`, numbers in plain decimal.
    static func jsonbText(_ value: Any) -> String {
        if let dict = value as? [String: Any] {
            return "{" + dict.keys.sorted().map { jsonbString($0) + ": " + jsonbText(dict[$0]!) }.joined(separator: ", ") + "}"
        }
        if let list = value as? [Any] {
            return "[" + list.map { jsonbText($0) }.joined(separator: ", ") + "]"
        }
        if let s = value as? String { return jsonbString(s) }
        if value is NSNull { return "null" }
        if let n = value as? NSNumber {
            if isBool(n) { return n.boolValue ? "true" : "false" }
            let d = n.doubleValue
            if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return Decimal(string: "\(d)").map { "\($0)" } ?? "\(d)"
        }
        return "null"
    }

    private static func jsonbString(_ s: String) -> String {
        var out = "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if c.value < 0x20 { out += String(format: "\\u%04x", c.value) } else { out.unicodeScalars.append(c) }
            }
        }
        return out + "\""
    }

    private static func checkKeys(_ d: [String: Any], allowed: Set<String>, in what: String) throws {
        for k in d.keys.sorted() where !allowed.contains(k) { throw ManifestError("unknown field `\(k)` in \(what)") }
    }

    private static func string(_ d: [String: Any], _ key: String, in what: String, length: ClosedRange<Int>) throws -> String {
        guard let s = d[key] as? String else { throw ManifestError("\(what): `\(key)` must be a string") }
        guard length.contains(s.count) else {
            throw ManifestError("\(what): `\(key)` must be \(length.lowerBound) to \(length.upperBound) characters")
        }
        return s
    }

    private static func checkId(_ id: String, in what: String) throws {
        let u = Array(id.unicodeScalars)
        let ok = u.first.map { $0.isASCII && ("a"..."z").contains($0) } == true
            && u.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
        guard ok else { throw ManifestError("\(what) id `\(id)`: a lowercase letter, then letters and digits") }
    }

    /// No control characters, and none of the bidi overrides and isolates.
    private static func checkPlain(_ s: String, _ what: String) throws {
        for c in s.unicodeScalars {
            if CharacterSet.controlCharacters.contains(c) || (0x202A...0x202E).contains(c.value) || (0x2066...0x2069).contains(c.value) {
                throw ManifestError("\(what) has a control or bidi character")
            }
        }
    }

    /// `{name}` placeholders must be known; `{{` and `}}` are literal braces.
    private static func checkPlaceholders(_ template: String, id: String) throws {
        let chars = Array(template)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "{" {
                if i + 1 < chars.count, chars[i + 1] == "{" { i += 2; continue }
                guard let close = chars[(i + 1)...].firstIndex(of: "}") else {
                    throw ManifestError("template of text `\(id)`: `{` without `}` (use `{{` for a brace)")
                }
                let name = String(chars[(i + 1)..<close])
                guard textPlaceholders.contains(name) else { throw ManifestError("template of text `\(id)`: unknown placeholder {\(name)}") }
                i = close + 1
            } else if c == "}" {
                guard i + 1 < chars.count, chars[i + 1] == "}" else {
                    throw ManifestError("template of text `\(id)`: `}` alone (use `}}` for a brace)")
                }
                i += 2
            } else {
                i += 1
            }
        }
    }

    private static func isBool(_ v: Any) -> Bool {
        guard let n = v as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    private static func bool(_ v: Any?) -> Bool? {
        guard let v, isBool(v) else { return nil }
        return (v as? NSNumber)?.boolValue
    }

    private static func double(_ v: Any?) -> Double? {
        guard let v, !isBool(v), let n = v as? NSNumber else { return nil }
        return n.doubleValue
    }

    private static func int(_ v: Any?) -> Int? {
        guard let d = double(v), d == d.rounded(), abs(d) < 1e9 else { return nil }
        return Int(d)
    }
}

/// One param as the app shows it, with its current value.
struct ParamControl: Identifiable {
    static let slotCount = 32

    var id: String
    var label: String
    var kind: ShaderManifest.Param.Kind
    var min: Float
    var max: Float
    var step: Float?
    var options: [String]
    var group: String?
    var slot: Int
    /// One value, or three (r, g, b in sRGB 0...1) for a colour. A choice holds its option's index.
    var value: [Float]

    static func controls(for manifest: ShaderManifest) -> [ParamControl] {
        var slot = 0
        return manifest.params.map { p in
            defer { slot += p.type == .color ? 3 : 1 }
            var value: [Float]
            switch p.type {
            case .float:
                value = [Float(p.min ?? 0)]
                if case .number(let n)? = p.defaultValue { value = [Float(n)] }
            case .toggle:
                value = [0]
                if case .bool(let b)? = p.defaultValue { value = [b ? 1 : 0] }
            case .choice:
                value = [0]
                switch p.defaultValue {
                case .number(let n)?: value = [Float(n)]
                case .text(let t)?: value = [Float(p.options.firstIndex(of: t) ?? 0)]
                default: break
                }
            case .color:
                value = [0, 0, 0]
                if case .text(let t)? = p.defaultValue, let rgb = Self.hex(t) { value = rgb }
            }
            return ParamControl(
                id: p.id, label: p.label, kind: p.type, min: Float(p.min ?? 0), max: Float(p.max ?? 1),
                step: p.step.map(Float.init), options: p.options, group: p.group, slot: slot, value: value)
        }
    }

    static func hex(_ text: String) -> [Float]? {
        var s = text
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return [Float((v >> 16) & 255) / 255, Float((v >> 8) & 255) / 255, Float(v & 255) / 255]
    }

    /// The 32 slots all controls fill, in manifest order.
    static func slots(_ controls: [ParamControl]) -> [Float] {
        var out = [Float](repeating: 0, count: slotCount)
        for c in controls {
            for (i, v) in c.value.enumerated() where c.slot + i < slotCount { out[c.slot + i] = v }
        }
        return out
    }
}
