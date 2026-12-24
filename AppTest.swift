import WebKit
import XCTest
@testable import OneMessageSecret

/// Läuft im simulierten iPhone in der echten App. Legt keine ID auf dem echten Server an.
final class AppTest: XCTestCase {
    @MainActor private func seite() async throws -> Haupt {
        for _ in 0..<120 {
            for s in UIApplication.shared.connectedScenes {
                if let h = (s as? UIWindowScene)?.windows.first?.rootViewController as? Haupt, h.web != nil, await wahr(h, "return typeof storeGet==='function'&&!!document.getElementById('intro')&&!document.getElementById('intro').hidden") { return h }
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw Fehler(text: "Die Seite ist nach 60 Sekunden nicht da")
    }

    @MainActor private func js(_ h: Haupt, _ t: String) async throws -> Any? {
        return try await h.web.callAsyncJavaScript(t, arguments: [:], in: nil, contentWorld: .page)
    }

    @MainActor private func wahr(_ h: Haupt, _ t: String) async -> Bool {
        return ((try? await js(h, t)) as? Bool) == true
    }

    @MainActor func test1Start() async throws {
        let h = try await seite()
        let ort = await wahr(h, "return location.href==='https://onemessagesecretmain.github.io/'&&isSecureContext")
        XCTAssertTrue(ort, "Adresse oder sicherer Kontext stimmt nicht")
        let krypto = await wahr(h, "const k=await crypto.subtle.generateKey({name:'X25519'},true,['deriveBits']);return !!k.privateKey&&wasmOk()&&document.getElementById('nowasm').hidden")
        XCTAssertTrue(krypto, "X25519 oder WebAssembly fehlt")
        let info = await wahr(h, "const i=JSON.parse(IOSN('info'));return i.h.length===64&&i.v>0")
        XCTAssertTrue(info, "Fingerabdruck der App fehlt")
        let db = await wahr(h, "return !!(await idb())")
        XCTAssertTrue(db, "Datenbank für Chats geht nicht auf")
        let medien = await wahr(h, "return !!navigator.mediaDevices&&!!navigator.mediaDevices.getUserMedia&&!!window.MediaRecorder")
        XCTAssertTrue(medien, "Kamera- und Mikrofon-Schnittstelle fehlt")
    }

    @MainActor func test2Tresor() async throws {
        let h = try await seite()
        let hin = await wahr(h, "storeSet(JSON.stringify({probe:'äöü🔒'.repeat(50000)}));return JSON.parse(storeGet()).probe==='äöü🔒'.repeat(50000)")
        XCTAssertTrue(hin, "Tresor schreiben und lesen (Schlüsselbund)")
        let frisch = try Tresor().lesen()
        XCTAssertNotNil(frisch, "Tresor lässt sich mit frischem Schlüssel aus dem Schlüsselbund nicht öffnen")
        let weg = await wahr(h, "storeDel();return storeGet()===null")
        XCTAssertTrue(weg, "Tresor löschen")
        XCTAssertNil(try Tresor().lesen())
    }

    @MainActor func test3NurVermittler() async throws {
        let h = try await seite()
        let fremd = await wahr(h, "try{await fetch('https://example.org/');return false}catch{return true}")
        XCTAssertTrue(fremd, "Fremde Adresse ist erreichbar")
        // Leere Anfrage: Der Vermittler lehnt sie ab, aber die Antwort zeigt, dass der Weg offen ist.
        let relay = await wahr(h, "const r=await fetch(RELAY+'/r/probe',{method:'POST',body:new Uint8Array(1)});return r.status>0")
        XCTAssertTrue(relay, "Vermittler nicht erreichbar")
    }

    @MainActor func test4NeuLaden() async throws {
        let h = try await seite()
        _ = try? await js(h, "window.alt=1;setTimeout(()=>location.reload(),0)")
        try await Task.sleep(nanoseconds: 3_000_000_000)
        let h2 = try await seite()
        let neu = await wahr(h2, "return window.alt===undefined&&typeof IOSN==='function'")
        XCTAssertTrue(neu, "Neu laden kam nicht aus dem App-Paket")
        _ = try? await js(h2, "location.href='https://example.org/'")
        try await Task.sleep(nanoseconds: 2_000_000_000)
        XCTAssertEqual(h2.web.url?.host, Haupt.host, "Die Seite ließ sich wegführen")
    }
}
