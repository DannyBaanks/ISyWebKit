# Matriz de paridad Safari ↔ WKWebView — YouTube Music

Estado: **PENDIENTE DE EJECUCIÓN**. Esta matriz es la plantilla de la Fase B. Ninguna
celda está marcada como DEMONSTRATED porque ISyWebKit aún no se ha ejecutado en un iPhone
físico. No se usa el simulador como evidencia de comportamiento multimedia.

## Condiciones de la prueba

| Dato | Valor a rellenar |
|---|---|
| Dispositivo (modelo) | |
| Versión de iOS | |
| Build de ISyWebKit (SHA-256 del IPA) | |
| Modo de contenido probado | móvil / escritorio (ambos) |
| Red | Wi-Fi / datos |
| Cuenta de Google | con sesión / sin sesión |
| Auriculares | ningunos / cable / Bluetooth (modelo) |
| Fecha y hora | |

## Leyenda

- **DEMONSTRATED** — observado en el iPhone físico, con captura o registro que lo respalda.
- **DIVERGENT** — funciona pero de forma distinta a Safari (describir la diferencia).
- **NOT_DEMONSTRATED** — no se probó o la prueba no concluyó.
- **UNSUPPORTED** — no funciona por restricción del proveedor o de iOS (describir el síntoma).

Cada celda debe llevar una nota con el síntoma observado y el identificador de la evidencia
(`Evidence/runs/<fecha>/...`).

## Matriz

| Capacidad | Safari móvil | Safari escritorio (petición de sitio de escritorio) | WKWebView móvil (ISyWebKit) | WKWebView escritorio (ISyWebKit) | Notas / evidencia |
|---|---|---|---|---|---|
| Carga del catálogo | | | | | |
| Búsqueda musical | | | | | |
| Reproducción visible | | | | | |
| Inicio de sesión | | | | | |
| Persistencia de sesión (cerrar y reabrir) | | | | | |
| Cambio de canción | | | | | |
| Metadatos multimedia (título/artista visible en la app) | | | | | |
| Centro de control de iOS | | | | | |
| Auriculares Bluetooth (play/pausa) | | | | | |
| Interrupciones multimedia (llamada, otra app) | | | | | |
| Retorno desde suspensión | | | | | |
| Reproducción autorizada con pantalla bloqueada | | | | | |

## Cómo obtener cada evidencia en ISyWebKit

1. Abre la vista **Diagnóstico** (icono de onda en la barra). Muestra el contrato JSON en vivo,
   la pista detectada, el estado de reproducción y el registro de eventos.
2. Para cada prueba, pulsa **Exportar JSON local**: se guardan `contract-<fecha>.json` y
   `diagnostics-<fecha>.json` en Documentos de la app (accesibles con la app Archivos).
3. Toma una captura de pantalla del iPhone para las capacidades visibles (Centro de control,
   pantalla bloqueada, reproductor).
4. Copia los archivos a `Evidence/runs/<fecha>/` y anota el nombre en la fila correspondiente.

## Protocolo por capacidad (resumen)

- **Carga del catálogo**: abrir la app en frío, esperar a que termine la carga (la barra de
  progreso desaparece), confirmar que se ven carruseles y que no aparece banner de error.
  Registrar `provider.loaded` en ms desde el registro.
- **Búsqueda musical**: usar la lupa del proveedor, buscar una canción, abrir un resultado.
- **Reproducción visible**: pulsar una canción y confirmar imagen y sonido con la app en primer
  plano. Registrar estado `playing` y `position_ms` creciendo en el contrato.
- **Inicio de sesión**: iniciar sesión con Google desde la interfaz del proveedor. Si Google
  rechaza autenticar en un WebView, anotar **UNSUPPORTED** con el mensaje exacto. No ocultar el
  cliente ni usar trucos.
- **Persistencia de sesión**: cerrar la app del selector de aplicaciones, reabrir, comprobar si
  la sesión y las cookies siguen (con "Persistir cookies" activado).
- **Cambio de canción**: pulsar siguiente dentro de la interfaz del proveedor y comprobar que el
  contrato emite `track.changed` con el nuevo id.
- **Metadatos multimedia**: comparar lo que muestra el Diagnóstico con lo que muestra la
  interfaz del proveedor (título, artista, álbum, duración).
- **Centro de control**: abrir Centro de control durante la reproducción; comprobar título,
  artista y portada. En WKWebView esto depende de que la página use Media Session y de que iOS
  lo exponga; si no aparece, es **UNSUPPORTED** o **DIVERGENT** según el caso.
- **Auriculares Bluetooth**: conectar, pulsar play/pausa desde los auriculares.
- **Interrupciones**: recibir una llamada u otra reproducción durante la pista; observar si se
  pausa y si se reanuda.
- **Retorno desde suspensión**: bloquear el iPhone 2 minutos, desbloquear, observar si la
  reproducción sigue y si el contrato se actualiza.
- **Pantalla bloqueada**: bloquear durante la reproducción y comprobar si el audio continúa.

## Registro de ejecuciones

| Fecha | Dispositivo / iOS | Build | Ejecutado por | Evidencia |
|---|---|---|---|---|
| | | | | |
