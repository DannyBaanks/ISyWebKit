import Foundation
import XCTest
@testable import ISyWebKitCore

final class ContractTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
        return try Data(contentsOf: url)
    }

    private func fixtureString(_ name: String) throws -> String {
        try XCTUnwrap(String(data: fixture(name), encoding: .utf8))
    }

    func testInitialSnapshotMatchesContractShape() throws {
        let snapshot = ProviderSnapshot()
        XCTAssertEqual(snapshot.schema, "music-provider.v1")
        XCTAssertEqual(snapshot.provider, "youtube_music")
        XCTAssertEqual(snapshot.playback.owner, "external_provider")
        XCTAssertEqual(snapshot.playback.state, .unknown)
        XCTAssertNil(snapshot.playback.positionMS)
        XCTAssertNil(snapshot.track.id)
        XCTAssertNil(snapshot.track.title)
        // Las capacidades solo declaran lo que el contenedor garantiza por construcción.
        XCTAssertTrue(snapshot.capabilities.search)
        XCTAssertTrue(snapshot.capabilities.metadata)
        XCTAssertFalse(snapshot.capabilities.play)
        XCTAssertFalse(snapshot.capabilities.pause)
        XCTAssertFalse(snapshot.capabilities.seek)
        XCTAssertFalse(snapshot.capabilities.next)
        XCTAssertFalse(snapshot.capabilities.previous)
    }

    func testJSONEncodingUsesSnakeCaseKeysAndMatchesFixture() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let produced = try encoder.encode(ProviderSnapshot())
        let expected = try JSONSerialization.jsonObject(with: fixtureString("expected_contract.json").data(using: .utf8)!)
        let actual = try JSONSerialization.jsonObject(with: produced)
        XCTAssertEqual(actual as? NSDictionary, expected as? NSDictionary)
    }

    func testRoundTripDecode() throws {
        let snapshot = ProviderSnapshot(
            track: TrackMetadata(id: "dQw4w9WgXcQ", title: "T", artist: "A", durationMS: 1000),
            playback: PlaybackSnapshot(state: .playing, positionMS: 500)
        )
        let data = try snapshot.jsonData()
        let decoded = try ProviderSnapshot.decode(data)
        XCTAssertEqual(decoded, snapshot)
    }

    func testBridgeEmitsTrackChangedThenMetadataUpdatedOnNewTrack() {
        var events: [ProviderEvent] = []
        let bridge = ProviderBridge(startSequence: 0, timestampMS: { 1_000 })
        bridge.setSink { events.append($0) }

        bridge.markReady()
        bridge.updateTrack(TrackMetadata(id: "dQw4w9WgXcQ", title: "Never Gonna Give You Up"))
        bridge.updateTrack(TrackMetadata(id: "dQw4w9WgXcQ", title: "Never Gonna Give You Up")) // sin cambios
        bridge.updateTrack(TrackMetadata(title: "Otra cosa")) // mismo id, título distinto

        XCTAssertEqual(events.map(\.kind), [.ready, .trackChanged, .metadataUpdated, .metadataUpdated])
        XCTAssertEqual(events.map(\.seq), [1, 2, 3, 4])
        XCTAssertEqual(events[1].detail, "dQw4w9WgXcQ")
    }

    func testBridgeKeepsKnownFieldsWhenNewReadIsEmpty() {
        let bridge = ProviderBridge()
        bridge.updateTrack(TrackMetadata(id: "dQw4w9WgXcQ", title: "Título", artist: "Artista"))
        bridge.updateTrack(TrackMetadata()) // lectura degradada: todo nil
        let track = bridge.current().track
        XCTAssertEqual(track.id, "dQw4w9WgXcQ")
        XCTAssertEqual(track.title, "Título")
        XCTAssertEqual(track.artist, "Artista")
    }

    func testBridgeTrackChangedFiresWhenIDChangesEvenIfTitleMissing() {
        var events: [ProviderEvent] = []
        let bridge = ProviderBridge()
        bridge.setSink { events.append($0) }
        bridge.updateTrack(TrackMetadata(id: "aaaaaaaaaaa"))
        bridge.updateTrack(TrackMetadata(id: "bbbbbbbbbbb"))
        XCTAssertEqual(events.map(\.kind), [.trackChanged, .metadataUpdated, .trackChanged, .metadataUpdated])
    }

    func testPlaybackOnlyEmitsOnChange() {
        var events: [ProviderEvent] = []
        let bridge = ProviderBridge()
        bridge.setSink { events.append($0) }
        bridge.updatePlayback(PlaybackSnapshot(state: .unknown))
        bridge.updatePlayback(PlaybackSnapshot(state: .playing, positionMS: 10))
        bridge.updatePlayback(PlaybackSnapshot(state: .playing, positionMS: 10))
        XCTAssertEqual(events.map(\.kind), [.playbackChanged])
        XCTAssertEqual(events.first?.detail, "playing")
    }

    func testErrorEventCarriesDetail() {
        var events: [ProviderEvent] = []
        let bridge = ProviderBridge()
        bridge.setSink { events.append($0) }
        bridge.reportError("navigation failed: -1004")
        XCTAssertEqual(events.first?.kind, .error)
        XCTAssertEqual(events.first?.detail, "navigation failed: -1004")
    }
}
