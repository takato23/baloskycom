#!/usr/bin/env python3
"""Arma build/ProtocolStripped.swift: una copia de Shared/Protocol.swift sin Network.

Saca los imports que no son Foundation y los bloques `extension NWConnection` /
`extension NWParameters` (todo lo que usa Network), y deja MessageType, Wire y los
structs Codable para poder probarlos en Linux.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SRC = os.path.join(ROOT, "Shared", "Protocol.swift")
OUT_DIR = os.path.join(HERE, "build")
OUT = os.path.join(OUT_DIR, "ProtocolStripped.swift")

STRIP_EXTENSIONS = ("NWConnection", "NWParameters", "NWListener", "NWEndpoint", "NWBrowser")


def strip_block(text, start):
    """Devuelve el índice justo después de la llave que cierra el bloque que empieza en `start`."""
    i = text.index("{", start)
    depth = 0
    in_string = False
    while i < len(text):
        c = text[i]
        if in_string:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_string = False
        elif c == '"':
            in_string = True
        elif c == "/" and text.startswith("//", i):
            i = text.index("\n", i)
            continue
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise SystemExit("prep.py: bloque sin cerrar en Protocol.swift")


def main():
    with open(SRC, encoding="utf-8") as f:
        text = f.read()

    # Imports: solo Foundation.
    text = re.sub(r"^import (?!Foundation\b)\w+\s*$\n?", "", text, flags=re.M)

    # Extensiones que dependen de Network.
    pattern = re.compile(r"^extension (%s)\b" % "|".join(STRIP_EXTENSIONS), re.M)
    while True:
        m = pattern.search(text)
        if not m:
            break
        end = strip_block(text, m.start())
        text = text[: m.start()] + "// [prep.py] extension %s quitada\n" % m.group(1) + text[end:]

    leftovers = [w for w in ("NWConnection", "NWParameters", "NWProtocol", "sec_protocol", "DispatchData")
                 if re.search(r"^[^/]*\b%s\b" % w, text, re.M)]
    if leftovers:
        sys.exit("prep.py: quedaron referencias a Network: %s" % ", ".join(leftovers))

    os.makedirs(OUT_DIR, exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("// GENERADO por Tests/linux/prep.py desde Shared/Protocol.swift. No editar.\n")
        f.write(text)
    print("prep.py: escribí", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
