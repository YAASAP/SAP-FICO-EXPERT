"""Traduit en anglais les fiches illustrées FICO EXPERT (FR -> EN) avec l'API Claude.

Usage : python translate_illus.py <dossier_html_fr> <dossier_sortie_en>
- Lit chaque illus_<id>.html (et fiche_*.html) du dossier d'entrée.
- Extrait les nœuds texte, traduit les chaînes uniques par lots (outil à sortie JSON forcée),
  puis reconstruit chaque page à l'identique (balises, repères numérotés, CSS) avec le texte anglais.
- Écrit illusen_<id>.html (ou fiche_<id>_en.html) dans le dossier de sortie.
Contrôle : même nombre de nœuds texte et même squelette de balises que la page française.
Variable d'environnement : ANTHROPIC_API_KEY.
"""
import html, json, os, re, sys, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor
from html.parser import HTMLParser
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from tapify import retarget  # noqa: E402

MODEL = os.environ.get("TRANSLATE_MODEL", "claude-sonnet-5-5")
LETTER = re.compile(r"[A-Za-zÀ-ÿ]")

SYSTEM = """You translate SAP FI/CO training sheets from French to English for an iPhone app.
Each input string is a UI text fragment: a screen title, a button, a field label, a table header or cell,
a status-bar message, a numbered legend, a tip or a pitfall.
Rules:
- Use the official English SAP GUI / IMG terminology (as in an English-logon SAP S/4HANA system):
  Société -> Company Code, Compte G/L -> G/L Account, Centre de coûts -> Cost Center, Centre de profit -> Profit Center,
  Pièce -> Document, Exercice -> Fiscal Year, Date comptable -> Posting Date, Clé de comptabilisation -> Posting Key,
  Enregistrer -> Save, Exécuter -> Execute, Simuler -> Simulate, Lettrage -> Clearing, Immobilisation -> Asset,
  Zone d'amortissement -> Depreciation Area, Nature comptable -> Cost Element, Type de pièce -> Document Type,
  Groupe de statut de zone -> Field Status Group, Fournisseur -> Supplier/Vendor, Client -> Customer,
  Ventilation de documents -> Document Splitting, IMG SAP de référence -> SAP Reference IMG, etc.
  SPRO path nodes must use the exact English IMG node names.
- Keep unchanged: transaction codes, table and field names, program names, message IDs (F5 201, KI 235…),
  account numbers, document numbers, codes and values like 1000, SA, EUR, X, S/H indicators, symbols (✓ ✔ ✖ ⊕ ▸ Σ).
- Keep amounts and dates as they are written (do not reformat numbers).
- Keep the same tone: short, concrete, imperative for steps. Do not add or drop information.
- A string may start or end with spaces or punctuation: keep that leading/trailing spacing and punctuation.
- Return exactly one translation per input string, in the same order: always answer by calling the "translations" tool, with no other text."""

TOOL = {
    "name": "translations",
    "description": "English translations, same order and same count as the input list.",
    "input_schema": {"type": "object", "properties": {"t": {"type": "array", "items": {"type": "string"}}}, "required": ["t"]},
}


class Tok(HTMLParser):
    """Découpe une page en segments : ('raw', texte HTML brut) ou ('txt', texte décodé)."""
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.seg, self.in_style = [], False

    def handle_starttag(self, tag, attrs):
        self.seg.append(("raw", self.get_starttag_text()))
        self.in_style = tag == "style"

    def handle_startendtag(self, tag, attrs):
        self.seg.append(("raw", self.get_starttag_text()))

    def handle_endtag(self, tag):
        self.seg.append(("raw", f"</{tag}>"))
        self.in_style = False

    def handle_data(self, data):
        if self.in_style or not LETTER.search(data):
            self.seg.append(("raw", html.escape(data, quote=False) if not self.in_style else data))
        else:
            self.seg.append(("txt", data))

    def handle_decl(self, decl):
        self.seg.append(("raw", f"<!{decl}>"))


def segments(text):
    p = Tok()
    p.feed(text)
    p.close()
    return p.seg


def split_ws(s):
    m = re.match(r"^(\s*)(.*?)(\s*)$", s, re.S)
    return m.group(1), m.group(2), m.group(3)


def call(batch, attempt=0):
    body = json.dumps({
        "model": MODEL, "max_tokens": 16000, "system": SYSTEM,
        "tools": [TOOL], "tool_choice": {"type": "auto"},
        "messages": [{"role": "user", "content": "Translate these " + str(len(batch)) + " strings:\n" + json.dumps(batch, ensure_ascii=False)}],
    }).encode()
    req = urllib.request.Request("https://api.anthropic.com/v1/messages", data=body, headers={
        "x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01", "content-type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            data = json.load(r)
        tu = [c for c in data["content"] if c["type"] == "tool_use"]
        if tu:
            out = tu[0]["input"]["t"]
        else:                                   # repli : tableau JSON dans le texte
            txt = "".join(c.get("text", "") for c in data["content"] if c["type"] == "text")
            out = json.loads(txt[txt.index("["): txt.rindex("]") + 1])
        if len(out) != len(batch):
            raise ValueError(f"{len(out)} traductions pour {len(batch)} chaînes")
        return out
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:500]
        if e.code in (400, 401, 403, 404):
            raise RuntimeError(f"API {e.code} : {detail}")
        if attempt < 3:
            time.sleep(10 * (attempt + 1))
            return call(batch, attempt + 1)
        raise RuntimeError(f"API {e.code} : {detail}")
    except Exception as e:
        if attempt < 3:
            time.sleep(5 * (attempt + 1))
            if len(batch) > 10 and attempt >= 1:          # lot trop gros ou mal compté : on le coupe en deux
                h = len(batch) // 2
                return call(batch[:h]) + call(batch[h:])
            return call(batch, attempt + 1)
        raise RuntimeError(f"échec de traduction : {e}")


def main(src, dst):
    src, dst = Path(src), Path(dst)
    dst.mkdir(parents=True, exist_ok=True)
    pages = sorted(list(src.glob("illus_*.html")) + list(src.glob("fiche_*.html")))
    segs = {p: segments(p.read_text(encoding="utf-8")) for p in pages}
    uniq, seen = [], set()
    for p in pages:
        for k, v in segs[p]:
            if k == "txt":
                core = split_ws(v)[1]
                if core not in seen:
                    seen.add(core)
                    uniq.append(core)
    print(f"{len(pages)} pages, {len(uniq)} chaînes uniques, {sum(map(len, uniq))} caractères")

    batches, cur, size = [], [], 0
    for s in uniq:
        if cur and (len(cur) >= 120 or size + len(s) > 9000):
            batches.append(cur)
            cur, size = [], 0
        cur.append(s)
        size += len(s)
    if cur:
        batches.append(cur)

    tr = {}
    with ThreadPoolExecutor(6) as ex:
        for i, (b, out) in enumerate(zip(batches, ex.map(call, batches)), 1):
            tr.update(zip(b, out))
            print(f"lot {i}/{len(batches)} traduit")

    bad = 0
    for p in pages:
        parts = []
        for k, v in segs[p]:
            if k == "raw":
                parts.append(v)
            else:
                a, core, z = split_ws(v)
                parts.append(a + html.escape(tr[core], quote=False) + z)
        en = "".join(parts)
        # contrôle : même squelette de balises
        fr_tags = [v for k, v in segs[p] if k == "raw" and v.startswith("<")]
        en_tags = [v for k, v in segments(en) if k == "raw" and v.startswith("<")]
        if fr_tags != en_tags:
            print(f"KO structure {p.name}")
            bad += 1
            continue
        en = retarget(en)   # liens « toucher pour expliquer » : libellé anglais
        name = ("illusen_" + p.name[len("illus_"):]) if p.name.startswith("illus_") else p.stem + "_en.html"
        (dst / name).write_text(en, encoding="utf-8")
    print(f"{len(pages) - bad}/{len(pages)} pages traduites")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
