# ISyWebKit V0 — Informe final

Fecha: 2026-11-28 (UTC) · Entorno de desarrollo: Linux (Ubuntu 24.04), Swift 6.4.2, xtool 1.24 + SDK Darwin slim ·
Sin macOS, sin Xcode, sin Apple ID en xtool, sin iPhone conectado durante el desarrollo.

## 1. Resumen

| Fase | Resultado | Clasificación |
|---|---|---|
| A — Micronavegador funcional | Código completo y **compilado para ios-arm64** (IPA verificado). Sin ejecutar en dispositivo. | Compilación: DEMONSTRATED · Ejecución: NOT_DEMONSTRATED |
| B — Paridad Safari/WKWebView | Matriz y protocolo listos (`Evidence/parity-matrix.md`). Sin datos. | NOT_DEMONSTRATED |
| C — Parser de metadatos | Implementado con degradación por selectores; **33/33 pruebas (parser, contrato, política y bloqueador) con fixtures sintéticos**. Sin validar contra el sitio real. | Lógica: DEMONSTRATED (fixtures) · Sitio real: NOT_DEMONSTRATED |
| D — Contrato de integración | `music-provider.v1` implementado, serializa `null` explícito, exportación JSON local en la app. | DEMONSTRATED (unitario) |
| E — Rendimiento | Instrumentación de hitos y registro; sin medición en dispositivo. | NOT_DEMONSTRATED |

Hipótesis principal: **no se puede confirmar ni refutar todavía**. Lo demostrado es que un
contenedor WebKit especializado se puede construir, compilar para iOS y exponer un contrato
limpio con muy poco código y cero dependencias externas. Lo no demostrado es exactamente lo
que la Fase B debe medir: cuánto del comportamiento de Safari se reproduce en WKWebView.

## 2. Qué se construyó

- **`ISyWebKitCore`** (sin UIKit/WebKit): `TrackMetadata`, `MetadataExtractor` + `PageScript`,
  `ProviderBridge`/`ProviderEvent`/`ProviderSnapshot`, `NavigationPolicy`,
  `BrowserConfiguration`, `PlaybackDiagnostics`.
- **`ISyWebKit`** (iOS): `WebContainer` (`WKWebView`, delegados de navegación, persistencia
  de sesión, timeout, observación del DOM sin polling), `ISyWebKitApp`, `ContentView`,
  `DiagnosticsView`.
- **Bloqueador de anuncios solo-YouTube** (`Browser/ContentRules.swift`): reglas declarativas
  de WebKit con `if-domain: *youtube.com`; cosmética + red, sin tocar el stream ni la API del
  reproductor (garantizado por tests). Interruptor en Diagnóstico.
- **Build**: `Package.swift` (dos layouts según `ISY_WEBKIT_IOS`), `xtool.yml`, `Info.plist`,
  `scripts/build-ipa.sh`.
- **Evidencia**: `Evidence/build/README.md` (log + SHA-256 + frameworks enlazados),
  `Evidence/parity-matrix.md`, `Evidence/contract-examples/`.

Tamaño: 2 módulos, ~1 300 líneas de Swift, 33 pruebas, 0 dependencias de terceros. El binario
enlaza solo Foundation, Combine, WebKit, UIKit y SwiftUI.

## 3. Decisiones técnicas relevantes

1. **Core puro separado de la capa iOS.** Permitió probar contrato, parser y política en Linux
   con XCTest antes de compilar para iOS. Los tests encontraron un fallo real de contrato
   (las claves `nil` se omitían en JSON) que se corrigió con `encode(to:)` explícito.
2. **Un solo `Package.swift` con dos layouts.** `swift test` en Linux excluye la capa iOS;
   `ISY_WEBKIT_IOS=1` produce el ejecutable que xtool necesita (xtool exige un único
   producto *library* con el nombre de `product`).
3. **Sin polling continuo.** `MutationObserver` sobre `ytmusic-player-bar` + cambio de URL
   notifican a Swift; Swift evalúa el script de extracción solo entonces.
4. **El script de extracción vive en el binario, no en la página.** La página solo avisa;
   actualizar selectores no requiere tocar el sitio ni inyectar lógica compleja.
5. **Validación conservadora en Swift.** `videoId` con formato exacto, URLs con esquema http(s),
   duraciones no negativas, estado no reconocido → `unknown`. Los campos conocidos prevalecen
   sobre lecturas degradadas (`merged`).
6. **No se oculta el cliente.** El User-Agent es el de Safari iOS/macOS (es lo que es: WebKit).
   `accounts.youtube.com` está permitido para el flujo de login legítimo; los desafíos HTTP se
   rechazan; no se almacenan contraseñas.

## 4. Limitaciones y riesgos

- **Google puede rechazar el login en un WebView.** Si ocurre: `UNSUPPORTED` documentado. No
  hay plan de elusión; la alternativa sería un mecanismo oficial de autenticación externa
  (fuera de V0).
- **Reproducción en segundo plano / pantalla bloqueada** depende de que YouTube Music use
  Media Session y de que iOS lo exponga en WKWebView. Es la pregunta central de la Fase B.
- **El DOM del proveedor cambia.** Los selectores actuales (`ytmusic-player-bar .title`,
  `.byline`, `#duration-text`) son los conocidos a fecha de este informe; el parser reporta
  `matchedSelectors` para detectar qué camino falló.
- **El bloqueador de anuncios es solo-YouTube y declarativo.** No elimina anuncios in-stream
  insertados por el servidor; no se parchea el reproductor con scripts para evitar el aviso
  anti-bloqueadores. Eficacia real en dispositivo: **NOT_DEMONSTRATED** (falta Fase B).
- **Sin icono de app** en el IPA (cosmético; se añade con un `Assets.xcassets` o un
  `CFBundleIcons` en el `Info.plist`).
- **La vista "Reintentar" del banner de error** aún no está conectada a una acción (la barra
  inferior sí tiene recarga).
- **`developerExtrasEnabled`** está activo solo en `DEBUG`; en release no.

## 5. Próximos pasos (en orden)

1. `xtool auth login` con tu Apple ID → firmar → `xtool install` en el iPhone.
2. Ejecutar la **matriz de paridad** (Fase B) con el protocolo de `Evidence/parity-matrix.md`.
   Exportar JSON desde Diagnóstico en cada prueba y archivar en `Evidence/runs/<fecha>/`.
3. Contraste del parser contra el sitio real: comparar lo que emite el contrato con lo que
   muestra la interfaz. Ajustar selectores y ampliar fixtures con un caso "sitio real".
4. Medir arranque, carga, latencia de metadatos, memoria y CPU en reposo (Fase E).
5. Solo después: decidir si ISyMusic consume este contrato como proveedor externo.

## 6. Experimento de falsificación — estado

| Criterio de falsificación | Estado |
|---|---|
| Diferencias fundamentales WKWebView ↔ Safari que impiden lo esencial | **Sin datos** (Fase B) |
| Metadatos no obtenibles por interfaces permitidas | **Sin datos en sitio real**; la vía DOM/`<video>`/`<meta>` es legítima y está implementada |
| Autenticación legítima incompatible con el contenedor | **Sin datos** (riesgo conocido) |
| Comportamiento multimedia depende de capacidades exclusivas de Safari | **Sin datos** (Fase B) |
| La integración exige reconstruir un navegador | **No**: ~1 100 líneas, sin navegador general |

Conclusión V0: la parte construible sin dispositivo está construida y verificada; la hipótesis
permanece abierta y el experimento de falsificación está diseñado para cerrarla con datos
físicos, no con suposiciones.
