import CryptoKit
import LocalAuthentication
import UIKit
import WebKit

/// Hülle von One Message Secret für das iPhone.
/// Die ganze App (index-ios.html) liegt fest im App-Paket. Aus dem Netz wird nie Code geladen: Die Seite darf nur
/// mit dem Vermittler (Server A) sprechen. Alles andere wird hier gesperrt.
final class Haupt: UIViewController, WKNavigationDelegate, WKUIDelegate, UIDocumentPickerDelegate {
    static let host = "onemessagesecretmain.github.io"
    static let seite = URL(string: "https://onemessagesecretmain.github.io/")!

    private(set) var web: WKWebView!
    private let tresor = Tresor()
    private let dateien = Dateien()
    private var html = ""
    private var pruefsumme = ""
    private var laedt = false
    private var hell = false
    private var speichernRuf: String?
    private var speichernDatei: URL?

    override var preferredStatusBarStyle: UIStatusBarStyle { return hell ? .darkContent : .lightContent }

    private var englisch: Bool { return UserDefaults.standard.string(forKey: "sprache") == "en" }
    private func t(_ de: String, _ en: String) -> String { return englisch ? en : de }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        if let u = Bundle.main.url(forResource: "index-ios", withExtension: "html"), let d = try? Data(contentsOf: u) {
            html = String(decoding: d, as: UTF8.self)
            pruefsumme = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
        }
        // Zweite Sperre neben der Inhaltsregel (CSP) in der Seite: Ins Netz geht es nur zum Vermittler.
        let regeln = """
        [{"trigger":{"url-filter":"^https?://","resource-type":["image","style-sheet","script","font","raw","svg-document","media","popup"]},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^https://oms-a\\\\.onemessagesecret\\\\.workers\\\\.dev/"},"action":{"type":"ignore-previous-rules"}}]
        """
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "nur-vermittler-1", encodedContentRuleList: regeln) { [weak self] liste, _ in
            self?.bauen(liste)
        }
    }

    private func bauen(_ liste: WKContentRuleList?) {
        // Ohne Sperrliste startet die App nicht. Lieber sichtbar stehen bleiben als ungeschützt laufen.
        guard let liste = liste, !html.isEmpty else {
            let a = UIAlertController(title: t("Die App kann nicht starten", "The app cannot start"), message: t("Installiere sie bitte neu.", "Please reinstall it."), preferredStyle: .alert)
            present(a, animated: true)
            return
        }
        let c = WKWebViewConfiguration()
        c.userContentController.add(liste)
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.dataDetectorTypes = []
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        c.preferences.isFraudulentWebsiteWarningEnabled = false // kein Abgleich von Adressen mit fremden Diensten
        let w = WKWebView(frame: view.bounds, configuration: c)
        w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        w.navigationDelegate = self
        w.uiDelegate = self
        w.isOpaque = false
        w.backgroundColor = .black
        w.scrollView.backgroundColor = .black
        w.scrollView.bounces = false
        w.scrollView.contentInsetAdjustmentBehavior = .never // die Seite hält selbst Abstand zu Kamera und Leiste
        w.allowsBackForwardNavigationGestures = false
        w.allowsLinkPreview = false
        w.isInspectable = false
        view.addSubview(w)
        web = w
        laden()
    }

    /// Zeigt die eingebaute Seite unter ihrer festen Adresse. Dabei geht keine Anfrage ins Netz.
    func laden() {
        dateien.alleWeg()
        laedt = true
        web.loadSimulatedRequest(URLRequest(url: Haupt.seite), responseHTML: html)
    }

    // MARK: Was die Seite laden darf

    private static func nebenseite(_ u: URL) -> String? {
        guard u.scheme == "https", u.host == host else { return nil }
        switch u.path {
        case "/datenschutz.html": return "datenschutz"
        case "/konto-loeschen.html": return "konto-loeschen"
        default: return nil
        }
    }

    // Die Namen für Objective-C stehen ausdrücklich da: Diese Sperren müssen auch mit künftigen Xcode-Versionen sicher aufgerufen werden.
    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let u = navigationAction.request.url else { decisionHandler(.cancel); return }
        let eigene = u.scheme == "https" && u.host == Haupt.host && u.port == nil && (u.path == "/" || u.path.isEmpty)
        if let f = navigationAction.targetFrame, f.isMainFrame, eigene {
            if laedt { decisionHandler(.allow); return }
            // Die Seite will sich neu laden: nie aus dem Netz, immer aus dem App-Paket.
            decisionHandler(.cancel)
            DispatchQueue.main.async { self.laden() }
            return
        }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated { oeffnen(u) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { laedt = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { laedt = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { laedt = false }
    // Stürzt der Anzeige-Prozess ab, startet die App gesperrt neu statt leer zu bleiben.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { laden() }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil // keine weiteren Fenster
    }

    private func oeffnen(_ u: URL) {
        if let n = Haupt.nebenseite(u) {
            present(UINavigationController(rootViewController: Nebenseite(n, titel: t("Fertig", "Done"))), animated: true)
        } else if let s = u.scheme?.lowercased(), ["https", "http", "mailto"].contains(s) {
            UIApplication.shared.open(u)
        }
    }

    // MARK: Kamera und Mikrofon (danach fragt iOS selbst noch einmal)

    @objc(webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(frame.isMainFrame && origin.protocol == "https" && origin.host == Haupt.host ? .grant : .deny)
    }

    // MARK: Brücke
    // Die Seite ruft prompt("OMS1", {f: Funktion, a: Werte}) auf und bekommt sofort eine Antwort.
    // Was länger dauert, meldet sich später über OMSA.cb(...).

    @objc(webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:)
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (String?) -> Void) {
        guard prompt == "OMS1", frame.isMainFrame, frame.securityOrigin.protocol == "https", frame.securityOrigin.host == Haupt.host,
              let d = defaultText?.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let f = o["f"] as? String, let a = o["a"] as? [String] else {
            completionHandler(nil)
            return
        }
        completionHandler(ruf(f, a))
    }

    private func antwort(_ ruf: String, _ gut: Bool, _ text: String) {
        guard let d = try? JSONSerialization.data(withJSONObject: [ruf, gut, text]) else { return }
        let js = "OMSA.cb(..." + String(decoding: d, as: UTF8.self) + ")"
        DispatchQueue.main.async { self.web.evaluateJavaScript(js, completionHandler: nil) }
    }

    /// Nur diese Funktionen kann die Seite aufrufen.
    private func ruf(_ f: String, _ a: [String]) -> String? {
        func w(_ i: Int) -> String { return i < a.count ? a[i] : "" }
        switch f {
        case "lang":
            UserDefaults.standard.set(w(0) == "en" ? "en" : "de", forKey: "sprache")
        case "storeGet":
            do { return try tresor.lesen() } catch { return "!" + ((error as? Fehler)?.text ?? "Tresor") }
        case "storeSet":
            do { try tresor.schreiben(w(0)); return "1" } catch { return nil }
        case "storeDel":
            tresor.loeschen()
        case "storeLost":
            let warum = w(0)
            DispatchQueue.main.async { self.tresorZu(warum) }
        case "reload":
            DispatchQueue.main.async { self.laden() }
        case "info":
            let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
            return "{\"h\":\"" + pruefsumme + "\",\"v\":" + String(Int(v) ?? 0) + "}"
        case "copy":
            // Bleibt auf diesem iPhone und wandert nicht über iCloud zu anderen Geräten.
            UIPasteboard.general.setItems([["public.utf8-plain-text": w(0)]], options: [.localOnly: true])
            return "1"
        case "paste": // iOS fragt vorher, ob die App einfügen darf
            let r = w(0)
            DispatchQueue.main.async { self.antwort(r, true, String((UIPasteboard.general.string ?? "").prefix(20000))) }
        case "open":
            if let u = URL(string: w(0)) { DispatchQueue.main.async { self.oeffnen(u) } }
        case "bars":
            farbe(w(0))
        case "fileNew":
            return dateien.neu(w(0))
        case "fileAdd":
            return dateien.dazu(w(0), w(1)) ? "1" : nil
        case "fileSave":
            let r = w(0), id = w(1)
            DispatchQueue.main.async { self.speichern(r, id) }
        case "share":
            let r = w(0), text = w(1), ids = Array(a.dropFirst(2))
            DispatchQueue.main.async { self.teilen(r, text, ids) }
        case "bioCan":
            return Tresor.bioDa() ? "1" : nil
        case "bioDel":
            tresor.bioWeg()
        case "bioSeal":
            bioEin(w(0), w(1))
        case "bioOpen":
            bioAuf(w(0), w(1), w(2))
        default:
            return nil
        }
        return nil
    }

    private func farbe(_ s: String) {
        guard s.count == 7, s.hasPrefix("#"), let n = Int(s.dropFirst(), radix: 16) else { return }
        let r = (n >> 16) & 255, g = (n >> 8) & 255, b = n & 255
        let c = UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        hell = r + g + b > 384
        view.backgroundColor = c
        web.backgroundColor = c
        web.scrollView.backgroundColor = c
        setNeedsStatusBarAppearanceUpdate()
    }

    private func oben() -> UIViewController {
        var v: UIViewController = self
        while let p = v.presentedViewController, !p.isBeingDismissed { v = p }
        return v
    }

    // MARK: Tresor geht nicht auf

    private func tresorZu(_ warum: String) {
        let a = UIAlertController(title: t("Tresor lässt sich nicht öffnen", "The vault cannot be opened"),
            message: t("Das iPhone gibt den Geräteschlüssel gerade nicht frei (\(warum)). Starte es neu und versuch es noch einmal. Hilft das nicht, bleibt nur eine Sicherung deiner ID.",
                       "The iPhone is not releasing the device key right now (\(warum)). Restart it and try again. If that does not help, only a backup of your ID can help."), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: t("Nochmal versuchen", "Try again"), style: .default) { _ in self.laden() })
        a.addAction(UIAlertAction(title: t("Alles löschen …", "Delete everything …"), style: .destructive) { _ in self.sicherLoeschen(warum) })
        oben().present(a, animated: true)
    }

    private func sicherLoeschen(_ warum: String) {
        let a = UIAlertController(title: t("Wirklich alles löschen?", "Really delete everything?"),
            message: t("ID, Kontakte und Chats auf diesem iPhone sind dann endgültig weg.", "The ID, contacts and chats on this iPhone will be gone for good."), preferredStyle: .alert)
        a.addAction(UIAlertAction(title: t("Abbrechen", "Cancel"), style: .cancel) { _ in self.tresorZu(warum) })
        a.addAction(UIAlertAction(title: t("Löschen", "Delete"), style: .destructive) { _ in
            self.tresor.loeschen()
            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { self.laden() }
        })
        oben().present(a, animated: true)
    }

    // MARK: Speichern und Teilen

    private func speichern(_ ruf: String, _ id: String) {
        guard speichernRuf == nil, let f = dateien.nehmen(id) else { antwort(ruf, false, "Speichern ging nicht."); return }
        speichernRuf = ruf
        speichernDatei = f
        let p = UIDocumentPickerViewController(forExporting: [f], asCopy: true)
        p.delegate = self
        oben().present(p, animated: true)
    }

    private func gespeichert(_ ja: Bool) {
        if let f = speichernDatei { Dateien.weg(f) }
        let r = speichernRuf
        speichernRuf = nil
        speichernDatei = nil
        if let r = r { antwort(r, true, ja ? "1" : "0") }
    }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { gespeichert(!urls.isEmpty) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { gespeichert(false) }

    private func teilen(_ ruf: String, _ text: String, _ ids: [String]) {
        let f = ids.compactMap { dateien.nehmen($0) }
        var dinge: [Any] = f
        if !text.isEmpty { dinge.insert(text, at: 0) }
        guard !dinge.isEmpty else { antwort(ruf, false, "Fehler"); return }
        let v = UIActivityViewController(activityItems: dinge, applicationActivities: nil)
        v.completionWithItemsHandler = { [weak self] _, fertig, _, _ in
            for x in f { Dateien.weg(x) }
            self?.antwort(ruf, true, fertig ? "1" : "0")
        }
        // Auf dem iPad braucht das Fenster einen Platz.
        v.popoverPresentationController?.sourceView = view
        v.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        oben().present(v, animated: true)
    }

    // MARK: Face ID und Touch ID

    private func bioFrage() -> LAContext {
        let c = LAContext()
        c.localizedFallbackTitle = "" // kein Umweg über den Geräte-Code
        c.localizedCancelTitle = t("Passwort nehmen", "Use password")
        c.localizedReason = t("One Message Secret entsperren", "Unlock One Message Secret")
        return c
    }

    private func bioEin(_ ruf: String, _ klar: String) {
        guard let d = Data(base64Encoded: klar) else { antwort(ruf, false, "Fehler"); return }
        let c = bioFrage()
        c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: c.localizedReason) { gut, _ in
            DispatchQueue.main.async {
                guard gut, let r = try? self.tresor.bioZu(d) else { self.antwort(ruf, false, "Abbruch"); return }
                self.antwort(ruf, true, "{\"iv\":\"" + r.iv.base64EncodedString() + "\",\"box\":\"" + r.box.base64EncodedString() + "\"}")
            }
        }
    }

    private func bioAuf(_ ruf: String, _ iv: String, _ box: String) {
        guard let i = Data(base64Encoded: iv), let b = Data(base64Encoded: box) else { antwort(ruf, false, "Fehler"); return }
        let c = bioFrage()
        let t = tresor
        DispatchQueue.global(qos: .userInitiated).async {
            let k = try? t.bioAuf(i, b, c)
            DispatchQueue.main.async { self.antwort(ruf, k != nil, k?.base64EncodedString() ?? "Abbruch") }
        }
    }
}

/// Datenschutz und Konto löschen: liegen im App-Paket, eigenes Fenster ohne JavaScript und ohne Netz.
final class Nebenseite: UIViewController, WKNavigationDelegate {
    private let name: String
    private let knopf: String

    init(_ name: String, titel: String) {
        self.name = name
        self.knopf = titel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: knopf, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let c = WKWebViewConfiguration()
        c.defaultWebpagePreferences.allowsContentJavaScript = false
        c.websiteDataStore = .nonPersistent()
        let w = WKWebView(frame: view.bounds, configuration: c)
        w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        w.navigationDelegate = self
        w.allowsLinkPreview = false
        view.addSubview(w)
        if let u = Bundle.main.url(forResource: name, withExtension: "html"), let s = try? String(contentsOf: u, encoding: .utf8) { w.loadHTMLString(s, baseURL: nil) }
    }

    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .other { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        guard navigationAction.navigationType == .linkActivated, let u = navigationAction.request.url else { return }
        if u.lastPathComponent == "konto-loeschen.html" {
            navigationController?.pushViewController(Nebenseite("konto-loeschen", titel: knopf), animated: true)
        } else if ["https", "http", "mailto"].contains(u.scheme ?? "") {
            UIApplication.shared.open(u)
        }
    }
}
