# Ejemplos del contrato `music-provider.v1`

Son ejemplos **sintéticos** generados desde el modelo Swift (mismo codificador que usa la
app). No son capturas de una sesión real; el fixture `Tests/ISyWebKitCoreTests/Fixtures/
expected_contract.json` es la referencia que comprueban los tests.

- `01-unknown.json` — estado inicial: nada detectado, todo `null`, `state: unknown`.
- `02-playing.json` — pista detectada y reproducción en curso (posición conocida).

Reglas que cumplen: campos desconocidos como `null`, capacidades solo verdaderas si están
verificadas, `owner` siempre `external_provider`.
