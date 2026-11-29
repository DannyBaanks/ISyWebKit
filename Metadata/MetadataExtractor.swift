import Foundation

/// Resultado en bruto que devuelve el script de extracción ejecutado dentro de la página.
///
/// El script solo lee lo que la página ya publica en el DOM/`document`; no toca cookies,
/// almacenamiento ni endpoints internos. Cada campo es opcional y el parser debe
/// degradarse sin fallar si el sitio cambia sus selectores.
public struct PageMetadata: Equatable, Sendable, Codable {
    /// `videoId` de la URL `watch?v=` o de `location.href`.
    public var videoID: String?
    public var title: String?
    public var artist: String?
    public var album: String?
    public var artworkURL: String?
    public var durationSeconds: Double?
    /// Estado observado en el elemento `<video>`/`<audio>` de la página, si existe.
    public var playerState: String?
    public var positionSeconds: Double?
    /// Lista de selectores que el script encontró; sirve como evidencia de qué camino funcionó.
    public var matchedSelectors: [String]?

    /// Claves tal como las emite `PageScript` (camelCase, no los nombres Swift).
    enum CodingKeys: String, CodingKey {
        case videoID = "videoId"
        case title, artist, album
        case artworkURL = "artworkUrl"
        case durationSeconds
        case playerState
        case positionSeconds
        case matchedSelectors
    }

    public init(
        videoID: String? = nil,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        artworkURL: String? = nil,
        durationSeconds: Double? = nil,
        playerState: String? = nil,
        positionSeconds: Double? = nil,
        matchedSelectors: [String]? = nil
    ) {
        self.videoID = videoID
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.durationSeconds = durationSeconds
        self.playerState = playerState
        self.positionSeconds = positionSeconds
        self.matchedSelectors = matchedSelectors
    }
}

/// Errores del parser. Todos son recuperables: el contenedor sigue funcionando, solo
/// deja de emitir metadatos.
public enum MetadataError: Error, Equatable, Sendable {
    /// El script devolvió algo que no es un objeto JSON.
    case malformedPayload
    /// El objeto JSON no tiene la forma esperada.
    case decodingFailed(String)
}

/// Convierte lo que publica la página en `TrackMetadata` + `PlaybackSnapshot`.
///
/// Es deliberadamente conservador: un `videoId` que no cumple el formato de YouTube se
/// descarta, una duración negativa se descarta, y un estado desconocido se mapea a
/// `unknown` en vez de adivinar.
public struct MetadataExtractor: Sendable {
    public init() {}

    public func track(from page: PageMetadata) -> TrackMetadata {
        let id = page.videoID.flatMap { TrackMetadata.isValidVideoID($0) ? $0 : nil }
        return TrackMetadata(
            id: id,
            title: nonEmpty(page.title),
            artist: nonEmpty(page.artist),
            album: nonEmpty(page.album),
            artworkURL: page.artworkURL.flatMap(Self.httpURL),
            canonicalURL: id.flatMap(TrackMetadata.canonicalURL(forVideoID:)),
            durationMS: page.durationSeconds.flatMap { $0.isFinite && $0 >= 0 ? Int(($0 * 1000).rounded()) : nil }
        )
    }

    public func playback(from page: PageMetadata) -> PlaybackSnapshot {
        PlaybackSnapshot(
            owner: "external_provider",
            state: Self.playbackState(fromPlayerState: page.playerState),
            positionMS: page.positionSeconds.flatMap { $0.isFinite && $0 >= 0 ? Int(($0 * 1000).rounded()) : nil }
        )
    }

    /// Decodifica el string que devuelve `evaluateJavaScript`.
    public func pageMetadata(fromJavaScriptResult result: Any?) throws -> PageMetadata {
        guard let result else { throw MetadataError.malformedPayload }
        let data: Data
        if let string = result as? String {
            data = Data(string.utf8)
        } else if let dict = result as? [String: Any] {
            data = try JSONSerialization.data(withJSONObject: dict)
        } else if let raw = result as? Data {
            data = raw
        } else {
            throw MetadataError.malformedPayload
        }
        // "No es JSON" y "es JSON pero no tiene la forma esperada" son fallos distintos.
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
            throw MetadataError.malformedPayload
        }
        do {
            return try JSONDecoder().decode(PageMetadata.self, from: data)
        } catch {
            throw MetadataError.decodingFailed("\(error)")
        }
    }

    /// Acepta solo URLs http(s) absolutas. `URL(string:)` por sí solo acepta casi cualquier
    /// cadena (percent-escapa espacios), así que no sirve como validación.
    static func httpURL(_ value: String) -> URL? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    /// Conveniencia: de resultado JS crudo a contrato.
    public func apply(_ result: Any?, to bridge: ProviderBridge) throws {
        let page = try pageMetadata(fromJavaScriptResult: result)
        bridge.updateTrack(track(from: page))
        bridge.updatePlayback(playback(from: page))
    }

    static func playbackState(fromPlayerState raw: String?) -> PlaybackState {
        guard let raw, let value = Int(raw) else { return .unknown }
        switch value {
        case 1: return .playing     // YT PlayerState.PLAYING
        case 2: return .paused      // PAUSED
        case 0: return .ended       // ENDED
        case 3: return .stalled     // BUFFERING
        default: return .unknown
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
