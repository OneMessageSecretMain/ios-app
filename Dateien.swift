import Foundation

/// Kurzlebige Dateien zum Teilen und Speichern. Liegen im Zwischenspeicher und werden danach und bei jedem Start gelöscht.
final class Dateien {
    private static let maxDatei = 500 << 20
    private static let maxAnzahl = 20
    private var offen: [String: URL] = [:]

    private static var ordner: URL { return FileManager.default.temporaryDirectory.appendingPathComponent("teilen", isDirectory: true) }

    static func aufraeumen() { try? FileManager.default.removeItem(at: ordner) }

    func neu(_ name: String) -> String? {
        guard offen.count < Dateien.maxAnzahl else { return nil }
        let id = UUID().uuidString
        let d = Dateien.ordner.appendingPathComponent(id, isDirectory: true)
        let gut = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        var n = String(name.unicodeScalars.map { gut.contains($0) ? Character($0) : "_" })
        n = String(n.suffix(80))
        while n.hasPrefix(".") { n.removeFirst() }
        if n.isEmpty { n = "Datei" }
        do {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            let f = d.appendingPathComponent(n)
            try Data().write(to: f, options: .completeFileProtectionUnlessOpen)
            offen[id] = f
            return id
        } catch { return nil }
    }

    func dazu(_ id: String, _ b64: String) -> Bool {
        guard let f = offen[id], let d = Data(base64Encoded: b64), let h = try? FileHandle(forWritingTo: f) else { return false }
        defer { try? h.close() }
        do {
            let ende = try h.seekToEnd()
            guard Int(ende) + d.count <= Dateien.maxDatei else { return false }
            try h.write(contentsOf: d)
            return true
        } catch { return false }
    }

    func nehmen(_ id: String) -> URL? { return offen.removeValue(forKey: id) }

    static func weg(_ f: URL) { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }

    /// Wird die Seite neu geladen, sind halbfertige Dateien wertlos.
    func alleWeg() {
        for f in offen.values { Dateien.weg(f) }
        offen.removeAll()
    }
}
