import Foundation

/// Capacidades declaradas por ISyWebKit. Cada `true` debe corresponder a una
/// funcionalidad **verificada** en dispositivo; hasta entonces permanece en `false`.
public struct ProviderCapabilities: Equatable, Sendable, Codable {
    public var search: Bool
    public var metadata: Bool
    public var play: Bool
    public var pause: Bool
    public var seek: Bool
    public var next: Bool
    public var previous: Bool

    public init(
        search: Bool = false,
        metadata: Bool = false,
        play: Bool = false,
        pause: Bool = false,
        seek: Bool = false,
        next: Bool = false,
        previous: Bool = false
    ) {
        self.search = search
        self.metadata = metadata
        self.play = play
        self.pause = pause
        self.seek = seek
        self.next = next
        self.previous = previous
    }

    /// Lo que ISyWebKit puede garantizar por construcción: existe una caja de búsqueda
    /// dentro de la interfaz del proveedor y el contenedor expone metadatos cuando el
    /// parser los obtiene. Nada más se declara en V0.
    public static let v0 = ProviderCapabilities(search: true, metadata: true)
}

/// Estado de reproducción observado en la página. `unknown` es el valor por defecto:
/// no se infiere "playing" si la página no lo confirma.
public enum PlaybackState: String, Codable, Sendable {
    case unknown
    case playing
    case paused
    case ended
    case stalled
}

public struct PlaybackSnapshot: Equatable, Sendable, Codable {
    /// Siempre `external_provider`: la reproducción ocurre dentro de WebKit, ISyWebKit
    /// no es dueño del stream.
    public var owner: String
    public var state: PlaybackState
    public var positionMS: Int?

    enum CodingKeys: String, CodingKey {
        case owner, state
        case positionMS = "position_ms"
    }

    public init(owner: String = "external_provider", state: PlaybackState = .unknown, positionMS: Int? = nil) {
        self.owner = owner
        self.state = state
        self.positionMS = positionMS
    }

    public static let unknown = PlaybackSnapshot()

    /// Codificación explícita para que `position_ms` aparezca como `null` cuando se desconoce.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(owner, forKey: .owner)
        try c.encode(state, forKey: .state)
        try c.encode(positionMS, forKey: .positionMS)
    }
}

/// Snapshot completo del contrato `music-provider.v1`. Es la única representación que la
/// aplicación consumidora debe conocer; nada del DOM ni de WebKit aparece aquí.
public struct ProviderSnapshot: Equatable, Sendable, Codable {
    public var schema: String
    public var provider: String
    public var track: TrackMetadata
    public var playback: PlaybackSnapshot
    public var capabilities: ProviderCapabilities

    public static let schemaVersion = "music-provider.v1"
    public static let providerName = "youtube_music"

    public init(
        schema: String = ProviderSnapshot.schemaVersion,
        provider: String = ProviderSnapshot.providerName,
        track: TrackMetadata = .unknown,
        playback: PlaybackSnapshot = .unknown,
        capabilities: ProviderCapabilities = .v0
    ) {
        self.schema = schema
        self.provider = provider
        self.track = track
        self.playback = playback
        self.capabilities = capabilities
    }

    public func jsonData(prettyPrinted: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if prettyPrinted { encoder.outputFormatting.insert(.prettyPrinted) }
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> ProviderSnapshot {
        try JSONDecoder().decode(ProviderSnapshot.self, from: data)
    }
}

/// Mantiene el estado actual del contrato y produce eventos cuando cambia.
///
/// `ProviderBridge` es la frontera del sistema: recibe actualizaciones desde el parser de
/// metadatos y desde la observación de reproducción, y decide qué evento emitir. No conoce
/// WKWebView ni el DOM.
public final class ProviderBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: ProviderSnapshot
    private var sequence: Int
    private var timestampMS: () -> Int
    private var sink: (@Sendable (ProviderEvent) -> Void)?

    public init(
        initial: ProviderSnapshot = ProviderSnapshot(),
        startSequence: Int = 0,
        timestampMS: @escaping () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.snapshot = initial
        self.sequence = startSequence
        self.timestampMS = timestampMS
    }

    public func setSink(_ sink: (@Sendable (ProviderEvent) -> Void)?) {
        lock.lock(); defer { lock.unlock() }
        self.sink = sink
    }

    public func current() -> ProviderSnapshot {
        lock.lock(); defer { lock.unlock() }
        return snapshot
    }

    /// Marca el proveedor como listo para usarse.
    public func markReady(detail: String? = nil) {
        emit(.ready, detail: detail)
    }

    /// Registra un error observado (navegación, script, decodificación).
    public func reportError(_ message: String) {
        emit(.error, detail: message)
    }

    /// Aplica una actualización de metadatos y emite `track.changed` (si cambió el
    /// identificador) y/o `metadata.updated` (si cambió cualquier campo).
    @discardableResult
    public func updateTrack(_ newTrack: TrackMetadata) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let old = snapshot.track
        guard old != newTrack else { return false }
        var updated = snapshot
        updated.track = merged(old, newTrack)
        snapshot = updated
        let events: [ProviderEvent] = [
            old.id != updated.track.id ? nextEvent(.trackChanged, detail: updated.track.id) : nil,
            nextEvent(.metadataUpdated, detail: nil),
        ].compactMap { $0 }
        emitLocked(events)
        return true
    }

    /// Aplica una observación de reproducción. Solo emite cuando cambia algo.
    @discardableResult
    public func updatePlayback(_ newPlayback: PlaybackSnapshot) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard snapshot.playback != newPlayback else { return false }
        snapshot.playback = newPlayback
        emitLocked([nextEvent(.playbackChanged, detail: newPlayback.state.rawValue)])
        return true
    }

    /// Reemplaza las capacidades declaradas y emite `capabilities.changed` si difieren.
    @discardableResult
    public func updateCapabilities(_ newCapabilities: ProviderCapabilities) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard snapshot.capabilities != newCapabilities else { return false }
        snapshot.capabilities = newCapabilities
        emitLocked([nextEvent(.capabilitiesChanged, detail: nil)])
        return true
    }

    // MARK: - Private

    /// Los campos conocidos prevalecen; una lectura nueva con `nil` no borra lo que ya se sabía.
    private func merged(_ old: TrackMetadata, _ new: TrackMetadata) -> TrackMetadata {
        TrackMetadata(
            id: new.id ?? old.id,
            title: new.title ?? old.title,
            artist: new.artist ?? old.artist,
            album: new.album ?? old.album,
            artworkURL: new.artworkURL ?? old.artworkURL,
            canonicalURL: new.canonicalURL ?? old.canonicalURL,
            durationMS: new.durationMS ?? old.durationMS
        )
    }

    private func nextEvent(_ kind: ProviderEventKind, detail: String?) -> ProviderEvent {
        sequence += 1
        return ProviderEvent(seq: sequence, timestampMS: timestampMS(), kind: kind, detail: detail)
    }

    private func emit(_ kind: ProviderEventKind, detail: String?) {
        lock.lock(); defer { lock.unlock() }
        emitLocked([nextEvent(kind, detail: detail)])
    }

    /// Requiere el lock tomado.
    private func emitLocked(_ events: [ProviderEvent]) {
        guard let sink else { return }
        lock.unlock()
        defer { lock.lock() }
        for event in events { sink(event) }
    }
}
