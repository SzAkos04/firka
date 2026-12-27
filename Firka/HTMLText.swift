import SwiftUI

/// Renders KRÉTA's HTML (homework, messages) with system font and dark-mode-friendly colors.
struct HTMLText: View {
    let html: String
    @State private var text: AttributedString?
    @ScaledMetric(relativeTo: .body) private var size = 17.0  // the body text size, as the text size setting makes it

    var body: some View {
        Group {
            if let text = text ?? Self.rendered(html, size) { Text(text).textSelection(.enabled) } else { Text(html.strippingTags) }
        }
        .task(id: "\(size)\(html)") {
            if let known = Self.rendered(html, size) { text = known; return }
            // iOS's importer works on the main thread, for a tenth of a second and more: not while the page slides in
            if text == nil { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            text = Self.render(html, size: size)
            if let text { Self.known.setObject(Known(text), forKey: Self.key(html, size)) }
        }
    }

    /// The texts opened before, as they were rendered; emptied by iOS when memory is short.
    private final class Known { let text: AttributedString; init(_ text: AttributedString) { self.text = text } }
    private static let known: NSCache<NSString, Known> = { let c = NSCache<NSString, Known>(); c.countLimit = 50; return c }()
    private static func key(_ html: String, _ size: Double) -> NSString { "\(size)\(html)" as NSString }
    private static func rendered(_ html: String, _ size: Double) -> AttributedString? { known.object(forKey: key(html, size))?.text }

    static func render(_ html: String, size: Double = 17) -> AttributedString? {
        // no images/scripts: the HTML importer would load remote resources synchronously on the main thread. The policy stops
        // every other way HTML can ask for one (CSS, table backgrounds, media, frames)
        let policy = "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'\">"
        // sizes and fonts written into the HTML (Word, tables) follow the text size setting as well; headings (h4 is
        // the text's size) and superscripts keep their proportion to it
        let style = """
            body{font-family:-apple-system;font-size:\(size)px} body *{font-family:inherit !important} sup,sub{font-size:smaller !important}
            h1{font-size:2em !important} h2{font-size:1.5em !important} h3{font-size:1.17em !important}
            body *:not(h1):not(h2):not(h3):not(sup):not(sub){font-size:inherit !important}
            """
        let safe = html.lineBreaksAsHTML.replacingOccurrences(of: String.notText + "|<(img|link|iframe)[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
        let styled = "\(policy)<style>\(style)</style>" + safe.listsAsText
        guard let ns = try? NSMutableAttributedString(
            data: Data(styled.utf8),
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil) else { return nil }
        ns.removeAttribute(.foregroundColor, range: NSRange(location: 0, length: ns.length))
        ns.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: ns.length))
        // an item's own paragraph starts beside its marker; then the marks go
        let all = { NSRange(location: 0, length: ns.length) }
        ns.mutableString.replaceOccurrences(of: "\u{E001}\\s*(?=[^\\s\u{E000}])|\u{E001}", with: " ", options: .regularExpression, range: all())
        ns.mutableString.replaceOccurrences(of: "\u{E000}", with: "", range: all())
        // trim trailing newlines the HTML importer adds
        while ns.string.hasSuffix("\n") { ns.deleteCharacters(in: NSRange(location: ns.length - 1, length: 1)) }
        return try? AttributedString(ns, including: \.uiKit)
    }
}

extension String {
    /// `<script>`/`<style>` blocks with their content, and soft hyphens (`softHyphen`): not text.
    static let notText = "<(script|style)[^>]*>[\\s\\S]*?</(script|style)\\s*>|\(softHyphen)|&shy;|&#173;|&#xAD;"

    /// Invisible until a line breaks at it, then a hyphen: what a school's text brings along splits words wrongly
    /// ("használa-tra"), so texts are shown without it.
    static let softHyphen = "\u{AD}"

    /// Lists as plain blocks with their numbers and bullets written out, between U+E000 and U+E001: iOS 27's importer leaves
    /// them out, so "a 2. és a 4." of a homework said nothing.
    var listsAsText: String {
        var lists: [(marker: (Int) -> String, next: Int)] = []
        return replacing(Self.listTag) { m in
            let closing = m.output[1].substring?.isEmpty == false, name = m.output[2].substring?.lowercased() ?? "", attributes = m.output[3].substring ?? ""
            /// `pattern`'s first group in the tag's attributes.
            func attribute(_ pattern: String) -> String? {
                (try? Regex("(?i)" + pattern).firstMatch(in: attributes))?.output[1].substring.map(String.init)
            }
            if closing {
                if name != "li" { _ = lists.popLast() }
                return "</div>"
            }
            if name == "ul" { lists.append(({ _ in "•" }, 1)) }
            if name == "ol" {
                let types = ["a": "lower-alpha", "A": "upper-alpha", "i": "lower-roman", "I": "upper-roman"]
                let format = attribute(#"((?:lower|upper)-(?:alpha|latin|roman))"#)?.lowercased() ?? attribute(#"\btype\s*=\s*["']?([ai])\b"#).flatMap { types[$0] }
                let list = NSTextList(markerFormat: .init(rawValue: "{\(format ?? "decimal")}"), options: 0)
                lists.append(({ list.marker(forItemNumber: $0) + "." }, attribute(#"\bstart\s*=\s*["']?(-?\d+)"#).flatMap { Int($0) } ?? 1))
            }
            guard name == "li" else { return "<div\(attributes)>" }
            if lists.isEmpty { lists.append(({ _ in "•" }, 1)) }  // an item without its list
            let last = lists.count - 1, n = attribute(#"\bvalue\s*=\s*["']?(-?\d+)"#).flatMap { Int($0) } ?? lists[last].next
            lists[last].next = n &+ 1
            return "<div\(attributes)>\u{E000}\(String(repeating: "\u{2003}", count: last))\(lists[last].marker(n))\u{E001}"
        }
    }
    nonisolated(unsafe) private static let listTag = try! Regex("(?i)<(/?)(ol|ul|li)\\b([^>]*)>")

    /// `&eacute;`, `&#337;`, `&#x171;` → é, ő, ű, in one pass (so `&amp;lt;` stays `&lt;`); unknown names stay as they are.
    var decodingEntities: String {
        var out = "", rest = startIndex
        for m in Self.entity.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let whole = Range(m.range, in: self), let r = Range(m.range(at: 1), in: self) else { continue }
            out += self[rest..<whole.lowerBound] + (Self.entityText(self[r]) ?? String(self[whole]))
            rest = whole.upperBound
        }
        return out + self[rest...]
    }

    private static func entityText(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return namedEntities[String(name)] }
        let hex = name.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
        return UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10).flatMap(Unicode.Scalar.init).map { String($0) }
    }

    /// NSRegularExpression: four times as fast here as Swift's Regex.
    private static let entity = try! NSRegularExpression(pattern: "&(#[xX]?[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);")
    /// What HTML editors write in Hungarian texts and in maths and science; letters in lower and upper case.
    private static let namedEntities: [String: String] = {
        var e = ["nbsp": " ", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "amp": "&", "ndash": "–", "mdash": "—",
                 "hellip": "…", "bdquo": "„", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "raquo": "»", "laquo": "«",
                 "deg": "°", "times": "×", "divide": "÷", "plusmn": "±", "sup1": "¹", "sup2": "²", "sup3": "³", "frac12": "½",
                 "frac14": "¼", "frac34": "¾", "middot": "·", "bull": "•", "euro": "€", "sect": "§", "le": "≤", "ge": "≥", "ne": "≠",
                 "sigmaf": "ς", "shy": ""]
        for (k, v) in ["aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ouml": "ö", "uuml": "ü",
                       "odblac": "ő", "udblac": "ű", "auml": "ä",
                       "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ",
                       "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "omicron": "ο", "pi": "π",
                       "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω"] {
            e[k] = v
            e[k.capitalizedFirst] = v.uppercased()
        }
        return e
    }()

    /// The text of HTML, for previews and searching. Remembered: list rows, and every letter typed in a search, ask again.
    var strippingTags: String {
        if let known = Self.stripped.object(forKey: self as NSString) { return known as String }
        let text = withoutTags
        Self.stripped.setObject(text as NSString, forKey: self as NSString)
        return text
    }
    /// Thread-safe; emptied by iOS when memory is short.
    nonisolated(unsafe) private static let stripped: NSCache<NSString, NSString> = { let c = NSCache<NSString, NSString>(); c.countLimit = 1000; return c }()

    private var withoutTags: String {
        // comments (Word's hold settings and styles), also one cut off at the end, and code: whichever starts first
        replacingOccurrences(of: "<!--(-?>|[\\s\\S]*?(-->|\\z))|" + Self.notText, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<br\\s*/?>|</(p|li|div|h\\d)>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[a-zA-Z/!?][^>]*(>|$)", with: "", options: .regularExpression)  // also a tag cut off at the end; "3 < 5" is text
            .decodingEntities
            // no blank lines in previews; from a run's first space only: tried from each of them, a message's 2000 took a sixth of a second
            .replacingOccurrences(of: "(?<!\\s)\\s*\n\\s*", with: "\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
