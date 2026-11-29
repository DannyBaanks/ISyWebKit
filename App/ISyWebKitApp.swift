import SwiftUI
import ISyWebKitCore

typealias WebContainerState = WebContainer.WebContainerState

@main
struct ISyWebKitApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .ignoresSafeArea()
        }
    }
}

/// Estado compartido: configuración, contrato y diagnósticos. Vive fuera de la vista para
/// que sobreviva a la rotación y al modo de diagnóstico.
@MainActor
final class AppModel: ObservableObject {
    @Published var configuration: BrowserConfiguration
    @Published var snapshot: ProviderSnapshot
    @Published var events: [ProviderEvent] = []
    @Published var diagnosticsVisible = false
    @Published var webState = WebContainerState.idle
    @Published var lastExportURL: URL?

    /// Comando de navegación pendiente que la barra emite y el contenedor consume.
    @Published var navigationCommand: NavigationCommand?
    /// `true` mientras el usuario desplaza la página: la barra flotante se aparta.
    @Published var isScrolling = false

    let bridge: ProviderBridge
    let diagnostics: PlaybackDiagnostics
    /// Sesión de audio y política de relanzado al volver del segundo plano.
    let audioSession: AudioSessionController

    /// Cambia cuando la configuración requiere recrear el contenedor web.
    @Published private(set) var generation = 0

    init(configuration: BrowserConfiguration = BrowserConfiguration()) {
        self.configuration = configuration
        let diagnostics = PlaybackDiagnostics()
        self.diagnostics = diagnostics
        self.bridge = ProviderBridge()
        // Categoría `playback` + UIBackgroundModes:audio (Info.plist) = el audio sigue al
        // minimizar. Sin las dos cosas, iOS pausa el reproductor.
        self.audioSession = AudioSessionController(policy: .relaunchIfPlaying, diagnostics: diagnostics)
        self.snapshot = bridge.current()
        bridge.setSink { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.snapshot = self.bridge.current()
                self.events.append(event)
                if self.events.count > 200 { self.events.removeFirst(self.events.count - 200) }
            }
        }
    }

    /// Cambia el modo de contenido; el contenedor se recrea con el nuevo User-Agent.
    func setContentMode(_ mode: SiteContentMode) {
        guard mode != configuration.contentMode else { return }
        configuration.contentMode = mode
        generation += 1
        diagnostics.log(.app, "modo de contenido → \\(mode.rawValue)")
    }

    func toggleSessionPersistence() {
        configuration.persistsSession.toggle()
        generation += 1
        diagnostics.log(.app, "persistencia de sesión → \\(configuration.persistsSession)")
    }

    /// Exporta el contrato y el registro de diagnóstico a un archivo JSON en el contenedor de la app.
    /// Activa o desactiva el relanzado automático del audio al volver del segundo plano.
    /// Si no había audio sonando, no se relanza nada (regla del usuario).
    func setBackgroundRelaunch(_ enabled: Bool) {
        audioSession.setPolicy(enabled ? .relaunchIfPlaying : .off)
        objectWillChange.send()
    }

    var backgroundRelaunchEnabled: Bool { audioSession.policy == .relaunchIfPlaying }

    /// Activa o desactiva el bloqueo de anuncios de YouTube (solo youtube.com).
    func toggleAdBlocking() {
        configuration.blockYouTubeAds.toggle()
        generation += 1
        diagnostics.log(.app, "bloqueo de anuncios de YouTube: \(configuration.blockYouTubeAds ? "activado" : "desactivado")")
    }

    func exportJSON() -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        do {
            let contract = try bridge.current().jsonData(prettyPrinted: true)
            let contractURL = dir.appendingPathComponent("contract-\(stamp).json")
            try contract.write(to: contractURL, options: .atomic)
            let diag = try diagnostics.exportJSON()
            try diag.write(to: dir.appendingPathComponent("diagnostics-\(stamp).json"), options: .atomic)
            diagnostics.log(.app, "contrato exportado")
            lastExportURL = contractURL
            return contractURL
        } catch {
            diagnostics.log(.app, "exportación falló: \\(error)")
            return nil
        }
    }
}
