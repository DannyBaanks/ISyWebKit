import SwiftUI
import ISyWebKitCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            WebContainer(
                configuration: model.configuration,
                bridge: model.bridge,
                diagnostics: model.diagnostics,
                navigationCommand: $model.navigationCommand,
                generation: model.generation,
                audioSession: model.audioSession,
                onScrollActivity: { scrolling in
                    Task { @MainActor in
                        if model.isScrolling != scrolling { model.isScrolling = scrolling }
                    }
                },
                onStateChange: { state in Task { @MainActor in model.webState = state } }
            )
            .id(model.generation)   // recrea el WKWebView cuando cambia el User-Agent o la sesión
            .ignoresSafeArea()

            VStack(spacing: 0) {
                if model.webState.isLoading {
                    ProgressView(value: model.webState.estimatedProgress)
                        .progressViewStyle(.linear)
                        .tint(.red)
                        .padding(.horizontal)
                }
                if let error = model.webState.lastError {
                    ErrorBanner(message: error) { model.navigationCommand = .reload }
                }
                ToolbarView(isScrolling: model.isScrolling)
            }
        }
        .sheet(isPresented: $model.diagnosticsVisible) {
            DiagnosticsView()
                .environmentObject(model)
        }
    }
}

private struct ErrorBanner: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.footnote)
                .lineLimit(2)
            Spacer()
            Button("Reintentar", action: onRetry)
                .font(.footnote.bold())
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.bottom, 6)
    }
}

/// Barra de navegación flotante.
///
/// Antes era una franja opaca pegada al borde inferior, y ahí YouTube Music dibuja su
/// reproductor: el recuadro del dominio lo tapaba (visto en dispositivo, 2026-11-29).
/// Ahora flota **por encima** del contenido, sin fondo que oculte nada, y se aparta con
/// un velo al hacer scroll para dejar ver el reproductor completo. Un toque la devuelve.
///
/// El relleno inferior reserva la altura del reproductor del sitio para que los controles
/// flotantes no caigan sobre él cuando está colapsado.
private struct ToolbarView: View {
    @EnvironmentObject private var model: AppModel
    /// `true` mientras el usuario hace scroll: la barra se aparta y se atenúa.
    var isScrolling: Bool = false

    var body: some View {
        HStack(spacing: 18) {
            control("chevron.left") { model.navigationCommand = .back }
                .disabled(!model.webState.canGoBack)
            control("chevron.right") { model.navigationCommand = .forward }
                .disabled(!model.webState.canGoForward)
            control("arrow.clockwise") { model.navigationCommand = .reload }

            Spacer(minLength: 8)

            Text(hostLabel)
                .font(.caption2.monospaced())
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 8)

            Button {
                model.setContentMode(model.configuration.contentMode == .desktop ? .mobile : .desktop)
            } label: {
                Text(model.configuration.contentMode.label)
                    .font(.caption2.bold())
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.white.opacity(0.10), in: Capsule())
            }

            control("waveform.path.ecg") { model.diagnosticsVisible = true }
        }
        // Sin `background(.ultraThinMaterial)`: el material sólido era lo que tapaba el
        // reproductor. Solo un velo tenue que se apaga al hacer scroll.
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background {
            // Velo muy tenue de arriba a abajo para que los iconos se lean sobre cualquier
            // carátula, sin bloquear la vista. En reposo se nota apenas; al hacer scroll
            // desaparece del todo.
            LinearGradient(
                colors: [.black.opacity(isScrolling ? 0.0 : 0.28), .black.opacity(isScrolling ? 0.0 : 0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        }
        .opacity(isScrolling ? 0.25 : 1.0)
        .animation(.easeOut(duration: 0.22), value: isScrolling)
    }

    private func control(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
    }

    private var hostLabel: String {
        model.webState.url?.host ?? "music.youtube.com"
    }
}

/// Vista de diagnóstico: contrato en vivo, eventos y exportación JSON local (Fase D, V0).
struct DiagnosticsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Section("Contrato music-provider.v1") {
                    Text(contractJSON)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                Section("Pista") {
                    LabeledContent("ID", value: model.snapshot.track.id ?? "—")
                    LabeledContent("Título", value: model.snapshot.track.title ?? "—")
                    LabeledContent("Artista", value: model.snapshot.track.artist ?? "—")
                    LabeledContent("Álbum", value: model.snapshot.track.album ?? "—")
                    LabeledContent("Duración", value: durationLabel)
                    LabeledContent("Estado", value: model.snapshot.playback.state.rawValue)
                    LabeledContent("Posición", value: positionLabel)
                    LabeledContent("Capacidades", value: capabilitiesLabel)
                }
                Section("Sesión") {
                    Toggle("Persistir cookies", isOn: Binding(
                        get: { model.configuration.persistsSession },
                        set: { _ in model.toggleSessionPersistence() }
                    ))
                    Text("Se usan los mecanismos oficiales de WebKit (WKWebsiteDataStore). No se almacenan contraseñas.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("Audio en segundo plano") {
                    Toggle("Relanzar el audio al volver", isOn: Binding(
                        get: { model.backgroundRelaunchEnabled },
                        set: { model.setBackgroundRelaunch($0) }
                    ))
                    Text("Con la app minimizada la música sigue sonando (categoría de audio *playback* + modo de fondo *audio*). Al volver, se relanza el reproductor **solo si había audio sonando**; si estaba en silencio o pausado, no se relanza nada. Desactiva esta opción si prefieres que al volver la música quede en pausa.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("Anuncios de YouTube") {
                    Toggle("Bloquear anuncios de YouTube", isOn: Binding(
                        get: { model.configuration.blockYouTubeAds },
                        set: { _ in model.toggleAdBlocking() }
                    ))
                    LabeledContent("Reglas aplicadas", value: model.webState.contentRuleCount > 0 ? "\(model.webState.contentRuleCount)" : "—")
                    LabeledContent("Anuncios bloqueados", value: "\(model.webState.adBlockCount)")
                    // Hosts bloqueados en esta sesión, con su número de cortes. Sirve para
                    // cazar patrones de anuncios con evidencia en vez de adivinar.
                    ForEach(Array(model.webState.blockedAdHosts.sorted { $0.value > $1.value }.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            Text(entry.key)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("×\(entry.value)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("Reglas declarativas de WebKit acotadas a *youtube.com: ocultan banners y overlays publicitarios y bloquean peticiones a servidores de anuncios de Google. No afectan a ningún otro dominio. No eliminan los anuncios insertados por el servidor dentro del vídeo. Si YouTube muestra el aviso de bloqueadores de anuncios, desactiva esta opción para recuperar la reproducción.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("Exportar") {
                    Button {
                        if model.exportJSON() != nil { copied = true }
                    } label: {
                        Label(copied ? "Exportado a Documentos" : "Exportar JSON local", systemImage: "square.and.arrow.up")
                    }
                }
                Section("Eventos (\(model.events.count))") {
                    ForEach(model.events.reversed(), id: \.seq) { event in
                        HStack {
                            Text(event.kind.rawValue).font(.caption.monospaced())
                            Spacer()
                            if let detail = event.detail { Text(detail).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
                Section("Registro (\(model.diagnostics.snapshot().count))") {
                    ForEach(Array(model.diagnostics.snapshot().suffix(60).enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.message).font(.caption2.monospaced())
                            Text("\(entry.phase.rawValue) · \(entry.timestampMS) ms")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Diagnóstico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } }
            }
        }
    }

    private var contractJSON: String {
        (try? model.snapshot.jsonData(prettyPrinted: true)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
    private var durationLabel: String {
        guard let ms = model.snapshot.track.durationMS else { return "—" }
        return String(format: "%d:%02d", ms / 60_000, (ms % 60_000) / 1_000)
    }
    private var positionLabel: String {
        guard let ms = model.snapshot.playback.positionMS else { return "—" }
        return String(format: "%d:%02d", ms / 60_000, (ms % 60_000) / 1_000)
    }
    private var capabilitiesLabel: String {
        let c = model.snapshot.capabilities
        var parts: [String] = []
        if c.search { parts.append("buscar") }
        if c.metadata { parts.append("metadatos") }
        if c.play { parts.append("play") }
        if c.pause { parts.append("pausa") }
        if c.seek { parts.append("seek") }
        if c.next { parts.append("siguiente") }
        if c.previous { parts.append("anterior") }
        return parts.isEmpty ? "ninguna" : parts.joined(separator: ", ")
    }
}
