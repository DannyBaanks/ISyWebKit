import Foundation
import XCTest
@testable import ISyWebKitCore

final class ContentRulesTests: XCTestCase {
    private let rules = ContentRules.youtubeAds

    /// Coincidencia de `url-filter` según WebKit: regex ICU sobre la URL completa, anclada
    /// al inicio (la documentación indica que el filtro se aplica desde el principio).
    private func filter(_ pattern: String, matches url: String) -> Bool {
        let regex = try! NSRegularExpression(pattern: "^(?:" + pattern + ")", options: [])
        let range = NSRange(url.startIndex..<url.endIndex, in: url)
        return regex.firstMatch(in: url, options: [], range: range) != nil
    }

    func testEveryRuleIsScopedToYouTubeOnly() {
        XCTAssertFalse(rules.isEmpty)
        for rule in rules {
            XCTAssertEqual(rule.trigger.ifDomain, ["*youtube.com"], "regla sin ámbito youtube.com: \(rule.trigger.urlFilter)")
        }
    }

    func testJSONUsesWebKitKeys() throws {
        let data = try ContentRules.jsonData()
        let json = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        XCTAssertEqual(json.count, rules.count)
        let first = json[0]
        let trigger = first["trigger"] as! [String: Any]
        let action = first["action"] as! [String: Any]
        XCTAssertEqual(trigger["if-domain"] as? [String], ["*youtube.com"])
        XCTAssertEqual(trigger["url-filter"] as? String, ".*")
        XCTAssertEqual(action["type"] as? String, "css-display-none")
        XCTAssertNotNil(action["selector"])
        // El resto son bloqueos de red.
        for rule in json.dropFirst() {
            XCTAssertEqual((rule["action"] as! [String: Any])["type"] as? String, "block")
        }
    }

    func testCosmeticSelectorsAreSimpleAndTargetAdsOnly() {
        for selector in ContentRules.cosmeticSelectors {
            // El motor de reglas de WebKit no admite pseudo-clases ni combinadores complejos.
            XCTAssertFalse(selector.contains(":"), "pseudo-clase no admitida: \(selector)")
            XCTAssertFalse(selector.contains(" "), "selector complejo no admitido: \(selector)")
            let adKeywords = ["ad", "promo", "sparkles", "mealbar", "statement-banner", "companion-slot"]
            XCTAssertTrue(
                adKeywords.contains { selector.contains($0) },
                "selector sin relación con anuncios: \(selector)"
            )
        }
    }

    func testNetworkFiltersBlockAdServersInsideYouTubeDocuments() {
        let urls = [
            "https://doubleclick.net/instream/ad_status.js",
            "https://securepubads.g.doubleclick.net/tag/js/gpt.js",
            "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js",
            "https://www.googleadservices.com/pagead/aclk?sa=L",
            "https://www.googletagservices.com/tag/js/gpt.js",
            "https://z.moatads.com/pixel.png",
            "https://www.youtube.com/pagead/conversion/?label=abc",
            "https://www.youtube.com/api/stats/ads?ver=2",
            "https://www.youtube.com/ptracking?video_id=dQw4w9WgXcQ",
            "https://www.youtube.com/get_midroll_info?ad_type=video",
        ]
        for url in urls {
            XCTAssertTrue(rules.dropFirst().contains { filter($0.trigger.urlFilter, matches: url) }, "debe bloquear \(url)")
        }
    }

    func testNetworkFiltersNeverTouchPlayerStreamsOrAPIs() {
        let urls = [
            "https://rr1---sn-xyz.googlevideo.com/videoplayback?mime=video/mp4",
            "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
            "https://lh3.googleusercontent.com/abc=w120-h120",
            "https://music.youtube.com/youtubei/v1/player?key=AIzaSyX",
            "https://www.youtube.com/youtubei/v1/player",
            "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://accounts.youtube.com/ServiceLogin",
            "https://www.googleapis.com/youtube/v3/videos",
            "https://www.gstatic.com/s/roboto/v30/KFOmCnqEu92Fr1Mu4mxK.woff2",
            "https://fonts.gstatic.com/s/roboto/v30/KFOmCnqEu92Fr1Mu4mxK.woff2",
            "https://www.youtube.com/s/desktop/versioned-assets/css/www-webroot.css",
            "https://play.google.com/log?format=json", // telemetría de la app, no un anuncio
        ]
        for url in urls {
            XCTAssertFalse(rules.dropFirst().contains { filter($0.trigger.urlFilter, matches: url) }, "NO debe bloquear \(url)")
        }
    }

    func testFiltersRejectLookalikeDomains() {
        // El subdominio es opcional pero el punto es obligatorio: no casa con "evildoubleclick.net".
        XCTAssertFalse(rules.dropFirst().contains { filter($0.trigger.urlFilter, matches: "https://evildoubleclick.net/x.js") })
        XCTAssertFalse(rules.dropFirst().contains { filter($0.trigger.urlFilter, matches: "https://doubleclick.net.evil.io/x.js") })
    }

    func testBlockingDefaultsToOn() {
        XCTAssertTrue(BrowserConfiguration().blockYouTubeAds)
    }
}

/// El build embebe las reglas en `Resources/content-rules.json`. Si ese archivo y el
/// código divergen, el primer arranque bloquearía con reglas viejas: este test lo impide.
final class EmbeddedContentRulesTests: XCTestCase {

    /// Localiza el JSON en el repo, subiendo desde el archivo de test.
    private func repoRulesURL() -> URL? {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = dir.appendingPathComponent("Resources/content-rules.json")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    func testEmbeddedRulesMatchTheCode() throws {
        let url = try XCTUnwrap(repoRulesURL(), "falta Resources/content-rules.json; ejecuta scripts/embed-content-rules.sh")
        let data = try Data(contentsOf: url)
        let embedded = try JSONDecoder().decode([ContentRule].self, from: data)
        let fromCode = ContentRules.youtubeAds

        XCTAssertEqual(embedded.count, fromCode.count,
                       "reglas embebidas desactualizadas: ejecuta scripts/embed-content-rules.sh")
        XCTAssertEqual(embedded, fromCode, "el JSON embebido no coincide con ContentRules.youtubeAds")
    }

    func testEveryEmbeddedRuleIsScopedToYouTube() throws {
        let url = try XCTUnwrap(repoRulesURL())
        let embedded = try JSONDecoder().decode([ContentRule].self, from: Data(contentsOf: url))
        for rule in embedded {
            XCTAssertEqual(rule.trigger.ifDomain, ContentRules.youtubeScope,
                           "toda regla debe estar acotada a *youtube.com: \(rule.trigger.urlFilter)")
        }
    }

    func testEmbeddedRulesNeverBlockTheAudioStream() throws {
        let url = try XCTUnwrap(repoRulesURL())
        let embedded = try JSONDecoder().decode([ContentRule].self, from: Data(contentsOf: url))
        for rule in embedded where rule.action.type == "block" {
            let f = rule.trigger.urlFilter
            for safe in ["googlevideo", "ytimg", "gstatic", "googleapis", "youtubei"] {
                XCTAssertFalse(f.contains(safe), "no debe bloquear \(safe): \(f)")
            }
        }
    }
}
