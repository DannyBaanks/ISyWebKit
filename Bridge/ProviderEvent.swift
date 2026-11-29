import Foundation

/// Eventos que ISyWebKit emite hacia la aplicación consumidora.
///
/// Los nombres son la identidad del contrato en la salida JSON; el orden de declaración
/// no es significativo.
public enum ProviderEventKind: String, Codable, CaseIterable, Sendable {
    case ready = "provider.ready"
    case error = "provider.error"
    case trackChanged = "track.changed"
    case metadataUpdated = "metadata.updated"
    case playbackChanged = "playback.changed"
    case capabilitiesChanged = "capabilities.changed"
}

/// Un evento del contrato con instante y secuencia, para que el consumidor pueda
/// ordenarlos y detectar pérdidas.
public struct ProviderEvent: Equatable, Sendable, Codable {
    public var seq: Int
    public var timestampMS: Int
    public var kind: ProviderEventKind
    /// Detalle legible (p. ej. el código de error en `provider.error`). Nunca incluye
    /// cookies, tokens ni contenido de la página.
    public var detail: String?

    public init(seq: Int, timestampMS: Int, kind: ProviderEventKind, detail: String? = nil) {
        self.seq = seq
        self.timestampMS = timestampMS
        self.kind = kind
        self.detail = detail
    }
}
