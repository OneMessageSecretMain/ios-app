import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct Fehler: Error { let text: String }

/// Tresor-Datei: Der Speicher der App (schon mit dem Passwort verschlüsselt) wird noch einmal mit AES-256-GCM verschlüsselt.
/// Der Schlüssel dafür liegt im Schlüsselbund dieses iPhones, wird nie gesichert und nie zu einem anderen Gerät übertragen.
/// Aufbau der Datei: "OMSI1" | 12 Byte Nonce, verschlüsselter Inhalt, 16 Byte Prüfwert
final class Tresor {
    private static let dienst = "com.onemessagesecret.app"
    private static let konto = "tresor"
    private static let kontoBio = "gesicht"
    private static let kopf = Data("OMSI1".utf8)
    private var schluessel: SymmetricKey?

    // MARK: Datei

    private static var ordner: URL {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    private var datei: URL { return Tresor.ordner.appendingPathComponent("tresor.bin") }

    /// Nichts von der App landet in der iCloud- oder Computer-Sicherung.
    static func nichtSichern() {
        let fm = FileManager.default
        try? fm.createDirectory(at: ordner, withIntermediateDirectories: true)
        let bibliothek = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        for u in [ordner, bibliothek.appendingPathComponent("WebKit")] {
            try? fm.createDirectory(at: u, withIntermediateDirectories: true)
            var x = u
            var w = URLResourceValues()
            w.isExcludedFromBackup = true
            try? x.setResourceValues(w)
        }
    }

    func lesen() throws -> String? {
        guard FileManager.default.fileExists(atPath: datei.path) else { return nil }
        let d = try Data(contentsOf: datei)
        guard d.count > Tresor.kopf.count + 28, d.prefix(Tresor.kopf.count) == Tresor.kopf else { throw Fehler(text: "Datei") }
        if schluessel == nil {
            guard let k = try Tresor.holen(Tresor.konto) else { throw Fehler(text: "Schlüssel fehlt") }
            schluessel = SymmetricKey(data: k)
        }
        let box = try AES.GCM.SealedBox(combined: Data(d.dropFirst(Tresor.kopf.count)))
        let klar = try AES.GCM.open(box, using: schluessel!, authenticating: Tresor.kopf)
        return String(decoding: klar, as: UTF8.self)
    }

    func schreiben(_ t: String) throws {
        if schluessel == nil {
            if FileManager.default.fileExists(atPath: datei.path) {
                _ = try lesen() // vorhandenen Schlüssel weiter benutzen, nie blind überschreiben
            } else {
                // Reste einer früheren Installation: Der Schlüsselbund überlebt das Löschen der App.
                Tresor.weg(Tresor.konto)
                Tresor.weg(Tresor.kontoBio)
                let neu = SymmetricKey(size: .bits256)
                try Tresor.ablegen(neu.withUnsafeBytes { Data($0) }, Tresor.konto, zugriff: nil)
                schluessel = neu
            }
        }
        let box = try AES.GCM.seal(Data(t.utf8), using: schluessel!, authenticating: Tresor.kopf)
        guard let c = box.combined else { throw Fehler(text: "Verschlüsseln") }
        try (Tresor.kopf + c).write(to: datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Erst den Schlüssel vernichten, dann die Datei: Danach ist auch eine Kopie der Datei wertlos.
    func loeschen() {
        Tresor.weg(Tresor.konto)
        Tresor.weg(Tresor.kontoBio)
        try? FileManager.default.removeItem(at: datei)
        schluessel = nil
    }

    // MARK: Schlüsselbund

    private static func frage(_ konto: String) -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: dienst,
                kSecAttrAccount as String: konto]
    }

    private static func ablegen(_ d: Data, _ konto: String, zugriff: SecAccessControl?) throws {
        var q = frage(konto)
        q[kSecValueData as String] = d
        if let z = zugriff {
            q[kSecAttrAccessControl as String] = z
        } else {
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw Fehler(text: "Schlüsselbund \(s)") }
    }

    private static func holen(_ konto: String, _ ctx: LAContext? = nil) throws -> Data? {
        var q = frage(konto)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        if let c = ctx { q[kSecUseAuthenticationContext as String] = c }
        var r: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &r)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess, let d = r as? Data else { throw Fehler(text: "Schlüsselbund \(s)") }
        return d
    }

    private static func weg(_ konto: String) {
        SecItemDelete(frage(konto) as CFDictionary)
    }

    // MARK: Face ID und Touch ID
    // Eigener Schlüssel, den der Schlüsselbund nur nach echter Prüfung herausgibt.
    // Kommt ein neues Gesicht oder ein neuer Finger dazu, macht iOS ihn ungültig.

    static func bioDa() -> Bool {
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    func bioWeg() { Tresor.weg(Tresor.kontoBio) }

    /// Läuft nach einer erfolgreichen Prüfung. Gibt Nonce und Umschlag zurück.
    func bioZu(_ klar: Data) throws -> (iv: Data, box: Data) {
        var e: Unmanaged<CFError>?
        guard let z = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, &e) else {
            throw Fehler(text: "Zugriffsschutz")
        }
        let k = SymmetricKey(size: .bits256)
        Tresor.weg(Tresor.kontoBio)
        try Tresor.ablegen(k.withUnsafeBytes { Data($0) }, Tresor.kontoBio, zugriff: z)
        let b = try AES.GCM.seal(klar, using: k)
        return (Data(b.nonce), b.ciphertext + b.tag)
    }

    /// Fragt nach Gesicht oder Finger. Wartet auf die Antwort, darum nie im Haupt-Faden aufrufen.
    func bioAuf(_ iv: Data, _ box: Data, _ ctx: LAContext) throws -> Data {
        guard box.count >= 16, let k = try Tresor.holen(Tresor.kontoBio, ctx) else { throw Fehler(text: "kein Schlüssel") }
        let b = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: box.dropLast(16), tag: box.suffix(16))
        return try AES.GCM.open(b, using: SymmetricKey(data: k))
    }
}
