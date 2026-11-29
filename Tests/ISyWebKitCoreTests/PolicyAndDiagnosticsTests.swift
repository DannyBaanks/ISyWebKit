import Foundation
import XCTest
@testable import ISyWebKitCore

final class PolicyAndDiagnosticsTests: XCTestCase {
    private let policy = NavigationPolicy.v0

    private func url(_ s: String) -> URL { URL(string: s)! }

    func testProviderNavigationIsAllowed() {
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://music.youtube.com/")), .allowMain)
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://music.youtube.com/watch?v=dQw4w9WgXcQ")), .allowMain)
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://accounts.youtube.com/ServiceLogin")), .allowMain)
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://www.youtube.com/")), .allowMain)
    }

    func testArbitraryDomainsAreBlocked() {
        for s in ["https://example.com/", "https://evil.youtube.com.attacker.io/", "http://music.youtube.com/",
                  "https://music.youtube.com.evil.io/", "ftp://music.youtube.com/", "https://localhost/", "file:///etc/passwd"] {
            XCTAssertEqual(policy.decideMainNavigation(to: url(s)), .block, "debe bloquear \(s)")
            XCTAssertTrue(policy.isExternal(url(s)))
        }
    }

    func testProviderSubresourcesAreAllowed() {
        XCTAssertTrue(policy.allowsResource(url("https://i.ytimg.com/vi/abc/hq.jpg")))
        XCTAssertTrue(policy.allowsResource(url("https://lh3.googleusercontent.com/x")))
        XCTAssertTrue(policy.allowsResource(url("https://www.googleapis.com/youtube/v3/videos")))
        XCTAssertTrue(policy.allowsResource(url("https://rr1---sn-xyz.googlevideo.com/videoplayback")))
        XCTAssertFalse(policy.allowsResource(url("https://attacker.example/track.js")))
        XCTAssertFalse(policy.allowsResource(url("http://i.ytimg.com/vi/abc/hq.jpg")))
    }

    func testAboutBlankAllowedButNotMain() {
        XCTAssertEqual(policy.decideMainNavigation(to: url("about:blank")), .allow)
    }

    func testContentModesProduceDistinctUserAgents() {
        let mobile = BrowserConfiguration(contentMode: .mobile).userAgent
        let desktop = BrowserConfiguration(contentMode: .desktop).userAgent
        XCTAssertNotEqual(mobile, desktop)
        XCTAssertTrue(mobile.contains("iPhone"))
        XCTAssertTrue(desktop.contains("Macintosh"))
        // Ambos se declaran WebKit/Safari: no se oculta la naturaleza del cliente.
        XCTAssertTrue(mobile.contains("AppleWebKit"))
        XCTAssertTrue(desktop.contains("AppleWebKit"))
    }

    func testDiagnosticsRecordsMilestonesOnce() {
        var clock = 0
        let diag = PlaybackDiagnostics(capacity: 10, now: { clock })
        clock = 5
        diag.mark("provider.loaded")
        clock = 9
        diag.mark("provider.loaded") // no debe sobrescribir
        XCTAssertEqual(diag.milestone("provider.loaded"), 5)
        XCTAssertNil(diag.milestone("never"))

        clock = 12
        diag.log(.navigation, "cargando", url: "https://music.youtube.com")
        let snapshot = diag.snapshot()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot[0].timestampMS, 12)
        XCTAssertEqual(snapshot[0].phase, .navigation)
    }

    func testDiagnosticsCapacityIsBounded() {
        var clock = 0
        let diag = PlaybackDiagnostics(capacity: 3, now: { clock })
        for i in 0..<10 { clock = i; diag.log(.metadata, "m\(i)") }
        XCTAssertEqual(diag.snapshot().count, 3)
        XCTAssertEqual(diag.snapshot().last?.message, "m9")
    }

    func testDiagnosticsExportIsJSON() throws {
        let diag = PlaybackDiagnostics(now: { 1 })
        diag.log(.bridge, "hola")
        let data = try diag.exportJSON()
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data))
    }
}
