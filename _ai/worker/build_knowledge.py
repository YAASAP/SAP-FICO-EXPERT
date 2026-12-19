"""Construit src/knowledge.json (texte brut des fiches) à partir de illus.bin déchiffré.
Usage : python build_knowledge.py <dossier_illus_html> <catalogue.json> <fiche_gratuite.html>...
Le fichier produit n'est jamais commité : il part seulement dans le Worker (privé)."""
import html, json, re, sys
from pathlib import Path

src, cat = Path(sys.argv[1]), json.load(open(sys.argv[2], encoding="utf-8"))
extra = [Path(p) for p in sys.argv[3:]]

def text_of(h):
    h = re.sub(r"<style.*?</style>", " ", h, flags=re.S)
    h = re.sub(r"<(br|/div|/li|/tr|/h1|/h2|/p|/ol)>", "\n", h)
    h = re.sub(r"<[^>]+>", " ", h)
    h = html.unescape(h)
    return re.sub(r"[ \t]+", " ", re.sub(r"\n\s*\n+", "\n", h)).strip()

out = []
for e in cat:
    f = src / f"illus_{e['id'].replace('/', '__')}.html"
    if not f.exists():
        f = next((p for p in extra if p.name == f"fiche_{e['id']}.html"), None)
    if not f:
        continue
    out.append({"id": e["id"], "code": e["code"], "title": e["title"], "module": e["module"],
                "text": (e.get("summary", "") + "\n" + text_of(f.read_text(encoding="utf-8")))[:6000]})
Path("src/knowledge.json").write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
print(f"{len(out)} fiches dans la base de l'assistant")
