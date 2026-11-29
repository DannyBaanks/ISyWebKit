import Foundation

/// Una entrada del registro de diagnóstico: qué pasó, cuándo y en qué fase.
public struct DiagnosticEntry: Equatable, Sendable, Codable {
    public enum Phase: String, Codable, Sendable {
        case app = "app"
        case navigation = "navigation"
        case page = "page"
        case metadata = "metadata"
        case playback = "playback"
        case bridge = "bridge"
    }

    public var timestampMS: Int
    public var phase: Phase
    public var message: String
    public var url: String?

    public init(timestampMS: Int, phase: Phase, message: String, url: String? = nil) {
        self.timestampMS = timestampMS
        self.phase = phase
        self.message = message
        self.url = url
    }
}

/// Registro en memoria con límite, y cronómetro de hitos para las métricas de la Fase E.
///
/// No guarda cookies, cuerpos de página ni tokens. Solo mensajes cortos escritos por el
/// propio ISyWebKit.
public final class PlaybackDiagnostics: @unchecked Sendable {
    public let startedAtMS: Int
    private let lock = NSLock()
    private var entries: [DiagnosticEntry] = []
    private var milestones: [String: Int] = [:]
    private let capacity: Int
    private let now: () -> Int

    public init(capacity: Int = 2_000, now: @escaping () -> Int = { Int(Date().timeIntervalSince1970 * 1000) }) {
        self.capacity = capacity
        self.now = now
        self.startedAtMS = now()
    }

    public func log(_ phase: DiagnosticEntry.Phase, _ message: String, url: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        entries.append(DiagnosticEntry(timestampMS: now(), phase: phase, message: message, url: url))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    /// Marca un hito la primera vez que ocurre (arranque, primera carga, primer metadato).
    public func mark(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        guard milestones[name] == nil else { return }
        milestones[name] = now() - startedAtMS
    }

    /// Milisegundos desde el arranque hasta el hito, o `nil` si aún no ocurrió.
    public func milestone(_ name: String) -> Int? {
        lock.lock(); defer { lock.unlock() }
        return milestones[name]
    }

    public var allMilestones: [String: Int] {
        lock.lock(); defer { lock.unlock() }
        return milestones
    }

    public func snapshot() -> [DiagnosticEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    public func exportJSON(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if prettyPrinted { encoder.outputFormatting.insert(.prettyPrinted) }
        return try encoder.encode(snapshot())
    }

    public static let milestoneAppReady = "app.ready"
    public static let milestoneProviderLoaded = "provider.loaded"
    public static let milestoneFirstMetadata = "metadata.first"
}
