import SwiftUI

/// Renders KRÉTA's HTML (homework, messages) with system font and dark-mode-friendly colors.
struct HTMLText: View {
    let html: String
    @State private var text: AttributedString?
    @ScaledMetric(relativeTo: .body) private var size = 17.0  // the body text size, as the text size setting makes it

    var body: some View {
        Group {
            if let text { Text(text).textSelection(.enabled) } else { Text(html.strippingTags) }
        }
        .task(id: "\(size)\(html)") { text = Self.render(html, size: size) }
    }

    static func render(_ html: String, size: Double = 17) -> AttributedString? {
        // no images/scripts: the HTML importer would load remote resources synchronously on the main thread
        let safe = html.replacingOccurrences(of: String.codeBlocks + "|<(img|link|iframe)[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
        let styled = "<style>body{font-family:-apple-system;font-size:\(size)px}</style>" + safe
        guard let ns = try? NSMutableAttributedString(
            data: Data(styled.utf8),
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil) else { return nil }
        ns.removeAttribute(.foregroundColor, range: NSRange(location: 0, length: ns.length))
        ns.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: ns.length))
        // trim trailing newlines the HTML importer adds
        while ns.string.hasSuffix("\n") { ns.deleteCharacters(in: NSRange(location: ns.length - 1, length: 1)) }
        return try? AttributedString(ns, including: \.uiKit)
    }
}

extension String {
    /// `<script>`/`<style>` blocks with their content: code, not text.
    static let codeBlocks = "<(script|style)[^>]*>[\\s\\S]*?</(script|style)\\s*>"

    /// `&eacute;`, `&#337;`, `&#x171;` → é, ő, ű, in one pass (so `&amp;lt;` stays `&lt;`); unknown names stay as they are.
    var decodingEntities: String {
        replacing(Self.entity) { m in
            let name = m.output[1].substring ?? ""
            if name.hasPrefix("#") {
                let hex = name.dropFirst().first.map { $0 == "x" || $0 == "X" } ?? false
                if let n = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10), let u = Unicode.Scalar(n) { return String(u) }
            } else if let v = Self.namedEntities[String(name)] {
                return v
            }
            return String(m.output[0].substring ?? "")
        }
    }

    // immutable: matching doesn't change it
    nonisolated(unsafe) private static let entity = try! Regex("&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);")
    /// What HTML editors write in Hungarian texts, lower and upper case.
    private static let namedEntities: [String: String] = {
        var e = ["nbsp": " ", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "amp": "&", "ndash": "–", "mdash": "—",
                 "hellip": "…", "bdquo": "„", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "raquo": "»", "laquo": "«"]
        for (k, v) in ["aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ouml": "ö", "uuml": "ü",
                       "odblac": "ő", "udblac": "ű"] {
            e[k] = v
            e[k.capitalizedFirst] = v.uppercased()
        }
        return e
    }()

    var strippingTags: String {
        replacingOccurrences(of: Self.codeBlocks, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<br\\s*/?>|</(p|li|div|h\\d)>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>|<[^>]*$", with: "", options: .regularExpression)  // also a tag cut off at the end
            .decodingEntities
            .replacingOccurrences(of: "\\s*\n\\s*", with: "\n", options: .regularExpression)  // no blank lines in previews
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
