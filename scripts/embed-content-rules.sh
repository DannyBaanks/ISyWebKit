#!/usr/bin/env bash
# Embebe la lista de reglas del bloqueador en el build.
#
# Problema real (2026-11-29): las reglas se generaban en runtime con
# ContentRules.jsonData(), así que el primer arranque las compilaba mientras YouTube
# Music ya estaba cargando. Resultado: en el primer arranque no bloqueaba nada.
#
# Este script serializa las reglas a un JSON que se copia como recurso del bundle.
# Al arrancar, se compila desde el recurso sin depender del código.
#
# usage: scripts/embed-content-rules.sh
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="${repo}/Resources/content-rules.json"

mkdir -p "$(dirname "$out")"
python3 - "$repo" "$out" <<'PY'
import json, re, sys, pathlib

repo, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
src = (repo / "Browser" / "ContentRules.swift").read_text(encoding="utf-8")

DECL = r"\[\s*String\s*\]\s*=\s*\[(.*?)\n    \]"

def block(name):
    m = re.search(name + r"\s*:\s*" + DECL, src, re.S)
    if not m:
        sys.exit(f"no se encontró {name} en ContentRules.swift")
    return re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))

def raw_block(name):
    m = re.search(name + r"\s*:\s*" + DECL, src, re.S)
    if not m:
        sys.exit(f"no se encontró {name}")
    return re.findall(r'#"(.*?)"#', m.group(1), re.S)

selectors = block("cosmeticSelectors")
filters = raw_block("networkFilters")
m = re.search(r"youtubeScope\s*=\s*\[([^\]]*)\]", src)
if not m:
    sys.exit("no se encontró youtubeScope")
scope = re.findall(r'"([^"]+)"', m.group(1))

if not selectors or not filters or not scope:
    sys.exit(f"listas vacías: selectores={len(selectors)} filtros={len(filters)}")

rules = [{
    "trigger": {"url-filter": ".*", "if-domain": scope},
    "action": {"type": "css-display-none", "selector": ", ".join(selectors)},
}]
rules += [{"trigger": {"url-filter": f, "if-domain": scope}, "action": {"type": "block"}} for f in filters]

out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps(rules, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"content-rules.json: {len(rules)} reglas ({len(selectors)} selectores, {len(filters)} filtros)")
PY
