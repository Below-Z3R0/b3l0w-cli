#!/usr/bin/env python3
"""Valida la i18n del plugin contra la regla del store oficial.

Cada clave del JSON es un segmento lowercase sin puntos; el anidamiento se
expresa con objetos. El código y el manifest usan paths con puntos que
resuelven contra ese árbol. Además, en/es tienen que tener las mismas hojas.
"""
import glob
import json
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
MANIFEST = RAIZ / "plugin.toml"


def aplanar(nodo, prefijo=""):
    hojas = {}
    for clave, valor in nodo.items():
        ruta = f"{prefijo}.{clave}" if prefijo else clave
        if isinstance(valor, dict):
            hojas.update(aplanar(valor, ruta))
        else:
            hojas[ruta] = valor
    return hojas


def claves_con_punto(nodo, prefijo=""):
    malas = []
    for clave, valor in nodo.items():
        ruta = f"{prefijo}.{clave}" if prefijo else clave
        if "." in clave:
            malas.append(ruta)
        if isinstance(valor, dict):
            malas.extend(claves_con_punto(valor, ruta))
    return malas


def main():
    texto = MANIFEST.read_text(encoding="utf-8")
    requeridas = set(re.findall(r'label_key\s*=\s*"([^"]+)"', texto))
    requeridas |= set(re.findall(r'description_key\s*=\s*"([^"]+)"', texto))
    codigo = "".join(
        Path(archivo).read_text(encoding="utf-8")
        for archivo in glob.glob(str(RAIZ / "**" / "*.luau"), recursive=True)
    )
    requeridas |= set(re.findall(r'\bT\("([^"]+)"\)', codigo))
    requeridas |= set(re.findall(r'\bT\("([^"]+)"\s*,', codigo))
    requeridas |= set(re.findall(r'\bC\.t\("([^"]+)"\)', codigo))
    requeridas |= set(re.findall(r'\bC\.t\("([^"]+)"\s*,', codigo))
    requeridas |= set(re.findall(r'noctalia\.tr\("([^"]+)"\)', codigo))

    errores = []
    arboles = {}
    for idioma in ("en", "es"):
        ruta = RAIZ / "translations" / f"{idioma}.json"
        try:
            arbol = json.loads(ruta.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            errores.append(f"{idioma}: JSON inválido: {exc}")
            continue
        malas = claves_con_punto(arbol)
        if malas:
            errores.append(f"{idioma}: claves con punto: {', '.join(malas)}")
        hojas = aplanar(arbol)
        faltan = sorted(requeridas - set(hojas))
        sobran = sorted(set(hojas) - requeridas)
        if faltan:
            errores.append(f"{idioma}: faltan {len(faltan)}: {', '.join(faltan)}")
        if sobran:
            errores.append(f"{idioma}: sobran {len(sobran)}: {', '.join(sobran)}")
        arboles[idioma] = hojas

    if len(arboles) == 2 and set(arboles["en"]) != set(arboles["es"]):
        errores.append("en/es no tienen las mismas hojas")

    if errores:
        print("i18n FAIL")
        for error in errores:
            print("  -", error)
        return 1
    print(f"i18n OK: {len(arboles['en'])} claves, en/es en paridad")
    return 0


if __name__ == "__main__":
    sys.exit(main())
