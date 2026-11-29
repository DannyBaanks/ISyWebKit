import Foundation

/// Representación estructurada de la pista que el proveedor está mostrando.
///
/// Todos los campos son opcionales: `nil` significa "desconocido"; nunca se inventa
/// información. Es el modelo que `ProviderBridge` serializa como `music-provider.v1`.
public struct TrackMetadata: Equatable, Sendable, Codable {
    public var id: String?
    public var title: String?
    public var artist: String?
    public var album: String?
    /// URL absoluta de la miniatura, tal como la publica el proveedor.
    public var artworkURL: URL?
    /// URL canónica del contenido (`https://music.youtube.com/watch?v=<id>`).
    public var canonicalURL: URL?
    public var durationMS: Int?

    /// Claves del contrato `music-provider.v1` (snake_case), independientes de los nombres Swift.
    enum CodingKeys: String, CodingKey {
        case id, title, artist, album
        case artworkURL = "artwork_url"
        case canonicalURL = "canonical_url"
        case durationMS = "duration_ms"
    }

    public init(
        id: String? = nil,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        artworkURL: URL? = nil,
        canonicalURL: URL? = nil,
        durationMS: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.canonicalURL = canonicalURL
        self.durationMS = durationMS
    }

    public static let unknown = TrackMetadata()

    /// Identificador de vídeo de YouTube Music validado (11 caracteres `[A-Za-z0-9_-]`).
    public static func isValidVideoID(_ value: String) -> Bool {
        value.count == 11 && value.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    /// URL canónica para un identificador de vídeo válido.
    public static func canonicalURL(forVideoID id: String) -> URL? {
        guard isValidVideoID(id) else { return nil }
        return URL(string: "https://music.youtube.com/watch?v=\(id)")
    }

    /// Codificación explícita: el contrato exige que los campos desconocidos aparezcan como
    /// `null`, no que se omitan (el codificador sintetizado descarta los `nil`).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encode(album, forKey: .album)
        try c.encode(artworkURL, forKey: .artworkURL)
        try c.encode(canonicalURL, forKey: .canonicalURL)
        try c.encode(durationMS, forKey: .durationMS)
    }
}
