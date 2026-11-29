import Foundation
import XCTest
@testable import ISyWebKitCore

final class MetadataExtractorTests: XCTestCase {
    private let extractor = MetadataExtractor()

    private func page(_ name: String) throws -> PageMetadata {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PageMetadata.self, from: data)
    }

    func testFullPageProducesCompleteTrack() throws {
        let track = extractor.track(from: try page("page_full.json"))
        XCTAssertEqual(track.id, "dQw4w9WgXcQ")
        XCTAssertEqual(track.title, "Never Gonna Give You Up")
        XCTAssertEqual(track.artist, "Rick Astley")
        XCTAssertEqual(track.album, "Whenever You Need Somebody")
        XCTAssertEqual(track.durationMS, 213_000)
        XCTAssertEqual(track.canonicalURL?.absoluteString, "https://music.youtube.com/watch?v=dQw4w9WgXcQ")
        XCTAssertEqual(track.artworkURL?.host, "lh3.googleusercontent.com")

        let playback = extractor.playback(from: try page("page_full.json"))
        XCTAssertEqual(playback.state, .playing)
        XCTAssertEqual(playback.positionMS, 42_500)
    }

    func testDegradedPageKeepsPlaybackButNoTrack() throws {
        let p = try page("page_site_changed.json")
        let track = extractor.track(from: p)
        XCTAssertNil(track.id)
        XCTAssertNil(track.title)
        XCTAssertNil(track.canonicalURL)
        // El <video> sigue informando estado aunque el DOM de la barra haya cambiado.
        XCTAssertEqual(extractor.playback(from: p).state, .playing)
        XCTAssertEqual(extractor.playback(from: p).positionMS, 3_200)
    }

    func testInvalidValuesAreDiscardedNotGuessed() throws {
        let p = try page("page_bad_id.json")
        let track = extractor.track(from: p)
        XCTAssertNil(track.id, "un id inválido no se acepta")
        XCTAssertNil(track.title, "una cadena vacía no es un título")
        XCTAssertEqual(track.artist, "Someone")
        XCTAssertNil(track.artworkURL, "una URL inválida no se acepta")
        XCTAssertNil(track.durationMS, "una duración negativa no se acepta")
        let playback = extractor.playback(from: p)
        XCTAssertEqual(playback.state, .unknown, "un estado no reconocido es unknown")
        XCTAssertNil(playback.positionMS)
    }

    func testJavaScriptStringResultIsDecoded() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/page_full", withExtension: "json"))
        let json = try String(contentsOf: url, encoding: .utf8)
        let p = try extractor.pageMetadata(fromJavaScriptResult: json)
        XCTAssertEqual(p.videoID, "dQw4w9WgXcQ")
    }

    func testDictionaryResultIsDecoded() throws {
        let dict: [String: Any] = ["videoId": "abcdefghijK", "playerState": "2", "positionSeconds": 1.5]
        let p = try extractor.pageMetadata(fromJavaScriptResult: dict)
        XCTAssertEqual(p.videoID, "abcdefghijK")
        XCTAssertEqual(extractor.playback(from: p).state, .paused)
        XCTAssertEqual(extractor.playback(from: p).positionMS, 1_500)
    }

    func testNilAndMalformedResultsThrow() {
        XCTAssertThrowsError(try extractor.pageMetadata(fromJavaScriptResult: nil)) { error in
            XCTAssertEqual(error as? MetadataError, .malformedPayload)
        }
        XCTAssertThrowsError(try extractor.pageMetadata(fromJavaScriptResult: "esto no es json")) { error in
            XCTAssertEqual(error as? MetadataError, .malformedPayload)
        }
        XCTAssertThrowsError(try extractor.pageMetadata(fromJavaScriptResult: 42)) { error in
            XCTAssertEqual(error as? MetadataError, .malformedPayload)
        }
    }

    func testEmptyObjectDecodesToUnknownEverything() throws {
        let p = try extractor.pageMetadata(fromJavaScriptResult: "{}")
        XCTAssertEqual(extractor.track(from: p), .unknown)
        XCTAssertEqual(extractor.playback(from: p), .unknown)
    }

    func testApplyFeedsBridge() throws {
        let bridge = ProviderBridge()
        let p = try page("page_full.json")
        let json = try JSONSerialization.data(withJSONObject: [
            "videoId": "dQw4w9WgXcQ", "title": "T", "playerState": "1", "positionSeconds": 1
        ])
        try extractor.apply(String(data: json, encoding: .utf8), to: bridge)
        XCTAssertEqual(bridge.current().track.id, "dQw4w9WgXcQ")
        XCTAssertEqual(bridge.current().playback.state, .playing)
    }

    func testVideoIDValidation() {
        XCTAssertTrue(TrackMetadata.isValidVideoID("dQw4w9WgXcQ"))
        XCTAssertTrue(TrackMetadata.isValidVideoID("abcdefghij_"))
        XCTAssertFalse(TrackMetadata.isValidVideoID("short"))
        XCTAssertFalse(TrackMetadata.isValidVideoID("dQw4w9WgXcQ!"))
        XCTAssertFalse(TrackMetadata.isValidVideoID("dQw4w9WgXcQextra"))
        XCTAssertNil(TrackMetadata.canonicalURL(forVideoID: "no"))
    }

    func testPageScriptIsSyntacticallyBalancedAndSelfInvoking() {
        XCTAssertTrue(PageScript.extraction.hasPrefix("(function() {"))
        XCTAssertTrue(PageScript.extraction.hasSuffix("})();\n    ") || PageScript.extraction.hasSuffix("})();"))
        // No debe tocar almacenamiento, cookies ni red.
        for forbidden in ["document.cookie", "localStorage", "sessionStorage", "fetch(", "XMLHttpRequest", "Authorization"] {
            XCTAssertFalse(PageScript.extraction.contains(forbidden), "el script no debe usar \(forbidden)")
        }
    }
}
