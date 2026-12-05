"""Generate the Readkit assets. Usage: python tools/generate-readme-art.py [port]."""

import json
import sys
import xml.etree.ElementTree as ET
from html import escape
from pathlib import Path
from urllib.request import Request, urlopen


ASSETS = Path(__file__).resolve().parents[1] / "assets"


def generate(project, port):
    request = Request(
        f"http://127.0.0.1:{port}/api/generate",
        data=json.dumps({"project": project}).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    with urlopen(request, timeout=15) as response:
        return json.load(response)["assets"]


def badge(label, value, theme):
    # Two-tone badge geometry from Readkit's cmd/genpreview, in the resong palette.
    left, right = (len(part) * 7 + 22 for part in (label, value))
    width = left + right
    label, value = escape(label), escape(value)
    return "\n".join([
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} 28" width="{width}" height="28" role="img" aria-label="{label}: {value}">',
        f'<rect width="{width}" height="28" rx="5" fill="{theme["canvas"]}"/>',
        f'<path d="M5 0h{left}v28H5a5 5 0 0 1-5-5V5a5 5 0 0 1 5-5z" fill="{theme["surface"]}"/>',
        f'<path d="M{left} 0h{right - 5}a5 5 0 0 1 5 5v18a5 5 0 0 1-5 5H{left}z" fill="{theme["surface2"]}"/>',
        '<g font-family="ui-monospace,Menlo,monospace" font-size="11" text-anchor="middle">',
        f'<text x="{left / 2}" y="18.5" fill="{theme["muted"]}">{label}</text>',
        f'<text x="{left + right / 2}" y="18.5" fill="{theme["text"]}" font-weight="600">{value}</text>',
        '</g>',
        '</svg>',
    ])


def architecture(svg):
    # Keep the native Readkit layout, but show the app flow instead of Readkit's
    # hard-coded document generation pipeline.
    labels = {
        "ARCHITECTURE MAP": "ARQUITETURA DO RESONG",
        "cliente": "Flutter",
        "HTTP / agente": "interface",
        "api": "Riverpod",
        "0 rotas": "estado do app",
        "core": "Motor Dart",
        "Project": "proxy local",
        "docs": "Fontes",
        "README / SVG": "serviços de música",
    }
    for original, replacement in labels.items():
        needle = f">{original}</text>"
        if needle not in svg:
            raise ValueError(f"architecture: Readkit label not found: {original}")
        svg = svg.replace(needle, f">{replacement}</text>", 1)
    return svg


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    project = json.loads((ASSETS / "readkit.project.json").read_text(encoding="utf-8"))["project"]
    theme = project["customTheme"]
    cards = generate(project, port)
    terminal_project = {
        **project,
        "terminalLines": [
            {"type": "cmd", "text": "cd app"},
            {"type": "cmd", "text": "flutter pub get"},
            {"type": "cmd", "text": "flutter analyze"},
            {"type": "cmd", "text": "flutter test --exclude-tags=live"},
        ],
    }
    hero = cards["hero"]
    # Recolor the stock window buttons without changing the animation.
    for original, role in zip(("#E1615A", "#E2A94F", "#6FBF7F"), ("err", "warn", "ok")):
        hero = hero.replace(original, theme[role])
    outputs = {
        "hero": hero,
        "terminal": generate(terminal_project, port)["terminal"],
        "readme/architecture": architecture(cards["architecture"]),
        "readme/license-badge": badge("licença", project["license"], theme),
        "readme/version-badge": badge("versão", project["version"], theme),
        "readme/platforms-badge": badge("plataformas", "4", theme),
    }
    for key, svg in outputs.items():
        root = ET.fromstring(svg)
        if root.tag != "{http://www.w3.org/2000/svg}svg":
            raise ValueError(f"{key}: expected an SVG")
        if key in {"hero", "terminal"} and root.find(".//{*}animate") is None:
            raise ValueError(f"{key}: Readkit animation is missing")
    for key, svg in outputs.items():
        path = ASSETS / f"{key}.svg"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(svg.replace("><", ">\n<") + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
