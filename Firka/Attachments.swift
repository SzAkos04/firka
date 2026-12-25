import SwiftUI
import QuickLook

/// Attachments of a teacher message: tap to download (once, then cached) and preview with Quick Look.
struct AttachmentList: View {
    let attachments: [Attachment]
    @Environment(AppStore.self) private var store
    @State private var loading: String?
    @State private var preview: URL?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Csatolmányok").font(.headline)
            ForEach(attachments) { a in
                Button { Task { await open(a) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: Self.icon(a.name))
                            .font(.title3)
                            .foregroundStyle(Color.accent)
                            .frame(width: 32)
                        Text(a.name).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer()
                        if loading == a.id { ProgressView() } else { Image(systemName: "arrow.down.circle").foregroundStyle(.secondary) }
                    }
                    .padding(12)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(loading != nil)
            }
        }
        .quickLookPreview($preview)
        .alert("Nem sikerült megnyitni", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func open(_ a: Attachment) async {
        loading = a.id
        defer { loading = nil }
        do {
            preview = try await store.download(a)
        } catch KretaError.http(404) {
            error = "Ez a fájl már nem érhető el a KRÉTÁ-ban."
        } catch KretaError.http(500) {
            error = "A KRÉTA hibát jelzett. Próbáld újra később."
        } catch KretaError.badAnswer {
            error = "A fájl nem a várt formában érkezett meg. Próbáld újra később."
        } catch {
            self.error = "Nem sikerült letölteni a fájlt. Próbáld újra."
        }
    }

    nonisolated static func icon(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "doc", "docx", "odt", "rtf", "txt": "doc.text"
        case "xls", "xlsx", "ods", "csv": "tablecells"
        case "ppt", "pptx", "odp": "rectangle.on.rectangle"
        case "jpg", "jpeg", "png", "heic", "gif": "photo"
        case "mov", "mp4", "m4v": "film"
        case "zip", "rar", "7z": "doc.zipper"
        default: "doc"
        }
    }
}

extension Attachment {
    /// An answer worth keeping as the file: not empty, and not an HTML page (a login or error page) unless an HTML file was asked for.
    /// - type: the answer's MIME type, when known: a page (text/html) for another kind of file is the server's own.
    static func isFile(_ data: Data, name: String, type: String? = nil) -> Bool {
        guard !data.isEmpty else { return false }
        let kind = (name as NSString).pathExtension.lowercased()
        if ["html", "htm"].contains(kind) { return true }
        if type?.lowercased().hasPrefix("text/html") == true { return false }
        // a PDF starts so within its first KB, as readers accept; another kind with a known start must have one, but any of
        // them: a PNG saved as .jpg, a DOCX as .doc and a password-protected .docx (OLE) are real files
        if kind == "pdf" { return data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil }
        if signatures[kind] != nil {
            return (signatures.values.joined() + [Array("%PDF-".utf8), Array("RIFF".utf8)]).contains { data.starts(with: $0) }
                || data.dropFirst(4).starts(with: Array("ftyp".utf8))  // HEIC, MP4
        }
        return !looksLikeHTML(data)
    }

    private static let zip: [[UInt8]] = [[0x50, 0x4B, 0x03, 0x04], [0x50, 0x4B, 0x05, 0x06]]
    private static let ole: [[UInt8]] = [[0xD0, 0xCF, 0x11, 0xE0]]
    private static let signatures: [String: [[UInt8]]] = [
        "png": [[0x89, 0x50, 0x4E, 0x47]], "jpg": [[0xFF, 0xD8, 0xFF]], "jpeg": [[0xFF, 0xD8, 0xFF]], "gif": [Array("GIF8".utf8)],
        "zip": zip, "docx": zip, "xlsx": zip, "pptx": zip, "odt": zip, "ods": zip, "odp": zip,
        "doc": ole, "xls": ole, "ppt": ole, "rtf": [Array("{\\rtf".utf8)],
    ]

    /// Markup first (after a BOM, spaces, comments or declarations) and a page's tags: an error or login page.
    static func looksLikeHTML(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(1024), as: UTF8.self).lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        return head.hasPrefix("<") && ["<html", "<!doctype html", "<head", "<body", "<title"].contains { head.contains($0) }
    }

    /// Every download of the account; logout deletes it.
    static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("attachments")
    }

    /// The original name (Quick Look and sharing use it), minus anything path-like.
    var safeFileName: String {
        let name = self.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return ["", ".", ".."].contains(name) ? "fajl" : name
    }
}

extension AppStore {
    /// Downloads an attachment into Caches (kept for next time; iOS may clear it when space is low).
    func download(_ a: Attachment) async throws -> URL {
        let dir = Attachment.folder.appendingPathComponent(a.id)
        let file = dir.appendingPathComponent(a.safeFileName)
        if FileManager.default.fileExists(atPath: file.path) {
            // an earlier build may have kept an empty file or an error page: checked again, and downloaded anew if so
            let head = (try? FileHandle(forReadingFrom: file)).flatMap { h in defer { try? h.close() }; return try? h.read(upToCount: 1024) }
            if let head, Attachment.isFile(head, name: a.name) { return file }
            try? FileManager.default.removeItem(at: file)
        }
        guard let provider else { throw KretaError.reauth }
        let account = Self.account
        let data: Data
        do { data = try await provider.download(a) } catch { reauthIfExpired(error, account: account); throw error }
        guard Self.account == account else { throw CancellationError() }  // not into the next account's cache
        guard Attachment.isFile(data, name: a.name) else { throw KretaError.badAnswer }  // not cached: tried again next time
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return file
    }
}
