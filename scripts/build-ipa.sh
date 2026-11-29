#!/usr/bin/env bash
# Compila ISyWebKit para ios-arm64 desde Linux con xtool y produce un IPA sin firmar.
# Requiere: xtool con el SDK Darwin instalado (`xtool sdk status`), Swift 6, python3, unzip, zip.
# usage: scripts/build-ipa.sh [salida.ipa]
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$repo/.build/xtool-ios"
out="${1:-$repo/.build/ISyWebKit-unsigned.ipa}"
out="$(realpath -m "$out")"

mkdir -p "$work"
exec 9>"$work/build.lock"
flock 9

# El paquete usa ISY_WEBKIT_IOS=1 para incluir el ejecutable (en Linux `swift test` lo omite).
# Las reglas del bloqueador se embeben en el bundle: si se generan sólo en runtime,
# el primer arranque compila mientras la página ya carga y no bloquea nada.
"$repo/scripts/embed-content-rules.sh"

export ISY_WEBKIT_IOS=1
(cd "$repo" && xtool dev build -c release --ipa)

built="$repo/xtool/ISyWebKit.ipa"   # xtool escribe en <repo>/xtool/
if [[ ! -f "$built" ]]; then
  echo "No se encontró $built" >&2
  exit 1
fi

# xtool deja variables $(...) sin resolver en Info.plist; se resuelven aquí, igual que en iSyCodeMovil.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unzip -q "$built" -d "$tmp"
python3 -I - "$tmp/Payload/ISyWebKit.app/Info.plist" <<'PY'
import plistlib, re, sys
path = sys.argv[1]
info = plistlib.load(open(path, "rb"))
values = {
    "PRODUCT_BUNDLE_IDENTIFIER": "dev.isyco.isywebkit",
    "EXECUTABLE_NAME": "ISyWebKit",
    "PRODUCT_NAME": "ISyWebKit",
}
def resolve(v):
    if isinstance(v, str):
        return re.sub(r"\$\((\w+)\)", lambda m: values[m.group(1)], v)
    if isinstance(v, list):
        return [resolve(x) for x in v]
    if isinstance(v, dict):
        return {k: resolve(x) for k, x in v.items()}
    return v
info = resolve(info)
info["MinimumOSVersion"] = "16.0"
left = [k for k, v in info.items() if isinstance(v, str) and "$(" in v]
if left:
    sys.exit(f"variables sin resolver: {left}")
plistlib.dump(info, open(path, "wb"), fmt=plistlib.FMT_BINARY)
print("Info.plist:", info["CFBundleIdentifier"], info["CFBundleShortVersionString"])
PY
# Copia las reglas al bundle. La app las prefiere al recurso y cae al generador sólo
# si el archivo no está (p. ej. en `swift test` sobre Linux).
rules="$repo/Resources/content-rules.json"
if [[ -f "$rules" ]]; then
  cp "$rules" "$tmp/Payload/ISyWebKit.app/content-rules.json"
  echo "reglas embebidas: $(python3 -c "import json,sys;print(len(json.load(open(sys.argv[1]))))" "$rules") en el bundle"
else
  echo "AVISO: no hay Resources/content-rules.json; el bloqueador se generará en runtime" >&2
fi

mkdir -p "$(dirname "$out")"
(cd "$tmp" && zip -qr "$out" Payload)
echo "IPA: $out"
sha256sum "$out"
