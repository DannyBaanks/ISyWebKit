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

    /// Regresión: `accounts.google.com` faltaba en la lista aunque el comentario lo daba por
    /// incluido, así que el login de YouTube Music se bloqueaba y el OAuth era imposible.
    func testGoogleSignInIsAllowedAsMainNavigation() {
        for s in [
            "https://accounts.google.com/ServiceLogin",
            "https://accounts.google.com/signin/v2/identifier",
            "https://accounts.google.com/o/oauth2/auth",
            "https://accounts.google.com.mx/ServiceLogin",
        ] {
            XCTAssertEqual(policy.decideMainNavigation(to: url(s)), .allowMain, "debe permitir \(s)")
            XCTAssertTrue(policy.isGoogleSignIn(url(s)), "\(s) debe reconocerse como flujo de login")
        }
    }

    /// El flujo de login se limita a los hosts de Google: no abre la puerta a nada más.
    func testGoogleSignInDoesNotWidenThePolicy() {
        for s in [
            "https://google.com/",                  // dominio raíz, no es login
            "https://mail.google.com/",
            "https://drive.google.com/",
            "https://accounts.google.com.evil.io/", // sufijo falso
            "https://evilaccounts.google.com/",
            "https://myaccount.google.com/",
        ] {
            XCTAssertEqual(policy.decideMainNavigation(to: url(s)), .block, "debe bloquear \(s)")
        }
    }

    /// Solo el flujo de Google es la excepción: el resto de dominios externos sigue fuera.
    func testOnlyGoogleSignInIsExemptFromTheProvider() {
        XCTAssertTrue(policy.isGoogleSignIn(url("https://accounts.google.com/x")))
        XCTAssertFalse(policy.isGoogleSignIn(url("https://music.youtube.com/")))
        XCTAssertFalse(policy.isGoogleSignIn(url("https://example.com/")))
        XCTAssertFalse(policy.isGoogleSignIn(url("about:blank")))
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

/// Regresión del agujero encontrado en dispositivo (2026-11-29): el popup a
/// `tc.googlesyndication.com` se abría porque los popups se juzgaban con
/// `allowsResource`, y esa lista incluía las redes de anuncios.
final class AdNetworkBlockingTests: XCTestCase {
    private let policy = NavigationPolicy.v0
    private func url(_ s: String) -> URL { URL(string: s)! }

    func testAdNetworksAreNeverMainNavigation() {
        for s in [
            "https://tc.googlesyndication.com/pagead/js/x.js",
            "https://googleads.g.doubleclick.net/pagead/id",
            "https://www.googleadservices.com/pagead/conversion",
            "https://www.googletagservices.com/tag/js/gpt.js",
            "https://www.google-analytics.com/collect",
            "https://www.googletagmanager.com/gtm.js",
            "https://x.moatads.com/e",
        ] {
            XCTAssertEqual(policy.decideMainNavigation(to: url(s)), .block, "no debe navegar a \(s)")
            XCTAssertTrue(policy.isExternal(url(s)))
        }
    }

    func testAdNetworksAreNeverResources() {
        for s in [
            "https://tc.googlesyndication.com/pagead/js/x.js",
            "https://securepubads.g.doubleclick.net/tag/js/gpt.js",
            "https://www.googleadservices.com/pagead/conversion",
        ] {
            XCTAssertFalse(policy.allowsResource(url(s)), "no debe cargar \(s)")
        }
    }

    func testAdNetworkDetectionIsExactNotSubstringFooled() {
        // El parecido no basta: un host que solo lo contiene no es la red de anuncios.
        XCTAssertFalse(policy.isAdNetwork(url("https://googlesyndication.com.evil.io/x")))
        XCTAssertFalse(policy.isAdNetwork(url("https://notdoubleclick.net/x")))
        XCTAssertTrue(policy.isAdNetwork(url("https://tc.googlesyndication.com/x")))
        XCTAssertTrue(policy.isAdNetwork(url("https://googlesyndication.com/x")))
    }

    /// Lo que el reproductor necesita no se rompe al cortar anuncios.
    /// Dominios reales observados en dispositivo dentro de YouTube Music (captura 2026-11-29).
    func testRealAdHostsSeenInDeviceAreBlocked() {
        for host in ["tpc.googlesyndication.com", "tc.googlesyndication.com",
                     "pagead2.googlesyndication.com", "securepubads.g.doubleclick.net"] {
            XCTAssertTrue(policy.isAdNetwork(url("https://\(host)/x")), "debe reconocer \(host)")
            XCTAssertEqual(policy.decideMainNavigation(to: url("https://\(host)/x")), .block)
            XCTAssertFalse(policy.allowsResource(url("https://\(host)/x")))
        }
    }

    /// Un anuncio bloqueado es intencional: no debe presentarse como error del proveedor.
    /// Este test documenta la clasificación que usa el contenedor para decidir el mensaje.
    func testBlockedAdsAreClassifiedAsIntentionalNotAsProviderError() {
        let ad = url("https://tpc.googlesyndication.com/x")
        XCTAssertTrue(policy.isAdNetwork(ad), "el contenedor lo trata como bloqueo intencional")
        let foreign = url("https://example.com/y")
        XCTAssertFalse(policy.isAdNetwork(foreign), "un dominio ajeno sí es error de navegación")
        XCTAssertEqual(policy.decideMainNavigation(to: foreign), .block)
    }

    func testPlaybackDependenciesStillAllowed() {
        for s in [
            "https://music.youtube.com/",
            "https://rr1---sn-xyz.googlevideo.com/videoplayback",
            "https://i.ytimg.com/vi/abc/hq.jpg",
            "https://lh3.googleusercontent.com/x",
            "https://www.googleapis.com/youtube/v3/videos",
            "https://fonts.gstatic.com/x.woff2",
        ] {
            XCTAssertTrue(policy.allowsResource(url(s)), "debe seguir permitido: \(s)")
        }
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://music.youtube.com/watch?v=x")), .allowMain)
        XCTAssertEqual(policy.decideMainNavigation(to: url("https://accounts.google.com/ServiceLogin")), .allowMain)
    }
}
