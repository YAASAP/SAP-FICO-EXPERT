#!/usr/bin/env python3
"""Fabrique de fiches SAP FICO EXPERT : contrôler, publier, plan du site.

  python _atelier/fabrique.py controler DOSSIER_BROUILLONS
  python _atelier/fabrique.py publier   DOSSIER_BROUILLONS --cles CHEMIN/cles-privees.json
  python _atelier/fabrique.py sitemap

Les brouillons (texte payant en clair) et cles-privees.json restent HORS du dépôt public.
Dépendance pour « publier » : pip install cryptography
"""
import argparse, base64, datetime, html, json, os, re, shutil, sys
from pathlib import Path

SITE_DIR = Path(__file__).resolve().parent.parent
URL = "https://yaasap.github.io/SAP-FICO-EXPERT/"
MODELE = "cfg-fi-structure.html"      # page en ligne servant de gabarit (style et script identiques)
MOTS_MIN = 1500                       # environ 3 pages
MENU_STRIPE_MAX = 200                 # limite du menu « Fiche choisie » du lien de paiement

TEXTES = ["slug", "code", "titre", "module", "intro", "ou", "cas"]
LISTES = {"spro": 1, "mecanisme": 3, "cle_utilisateur": 2, "etapes": 5, "a_savoir": 3,
          "pieges": 3, "controles": 2, "liees": 1, "sources": 1}
# Jamais dans une fiche : client, système réel, secrets, adresses e-mail
INTERDITS = {
    "nom de client ou d'ESN": r"cdiscount|\bviseo\b|tenth revolution|sabena",
    "système ou objet propre à une mission": r"a0[26]sapas\d+|\bSD1\b|\bSQ1\b|\b900000027\b",
    "adresse e-mail": r"[\w.+-]+@[\w-]+\.\w+",
    "clé secrète": r"sk_live_|rk_live_|whsec_|ghp_|sk-ant-|xkeysib-",
    "texte à compléter": r"\bTODO\b|\bTBD\b|à compléter|lorem ipsum",
}
ATLAS = {"SAP FI": ("atlas_ob_oa.html", "Atlas OB et OA", "Le paramétrage FI pas à pas, avec les transactions OB et OA expliquées."),
         "SAP MM-FI": ("atlas_mmfi.html", "Atlas MM-FI", "Les flux MM vers FI : détermination des comptes, GR/IR, factures.")}
ATLAS_DEFAUT = ("atlas_astuces.html", "Atlas des fiches de paramétrage", "Les fiches de paramétrage pour construire un module propre.")


def lire(p):
    return Path(p).read_text(encoding="utf-8")


def entrees_catalogue(cat):
    bloc = re.search(r'<ul class="list">(.*?)</ul>', cat, re.S)
    if not bloc:
        sys.exit("catalogue.html : liste introuvable")
    return re.findall(r'<a href="([^"]+)"><span class="k">([^<]*)</span>', bloc.group(1))


def controler(dossier):
    """Renvoie (fiches valides, erreurs)."""
    dossier = Path(dossier).resolve()
    if dossier == SITE_DIR or SITE_DIR in dossier.parents:
        sys.exit("Refus : le dossier des brouillons est dans le dépôt public. Place-le ailleurs.")
    fichiers = sorted(dossier.glob("*.json"))
    fichiers = [f for f in fichiers if not f.name.startswith("cles-privees")]
    if not fichiers:
        sys.exit(f"Aucun brouillon .json dans {dossier}")
    entrees = entrees_catalogue(lire(SITE_DIR / "catalogue.html"))
    modules = {m for h, m in entrees if "/" not in h}
    fiches, erreurs, vus = [], [], set()
    for f in fichiers:
        err = []
        try:
            d = json.loads(lire(f))
            assert isinstance(d, dict)
        except Exception as e:
            erreurs.append(f"{f.name} : JSON illisible ({e})"); continue
        for k in TEXTES:
            if not isinstance(d.get(k), str) or not d[k].strip():
                err.append(f"champ « {k} » manquant")
        for k, n in LISTES.items():
            v = d.get(k)
            if not isinstance(v, list) or len(v) < n or not all(isinstance(x, str) and x.strip() for x in v):
                err.append(f"« {k} » : au moins {n} élément(s) de texte")
        if not err:
            if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", d["slug"]):
                err.append("slug : minuscules, chiffres et tirets seulement")
            elif (SITE_DIR / f"{d['slug']}.html").exists() or d["slug"] in vus:
                err.append(f"slug « {d['slug']} » déjà utilisé (aucune page existante n'est écrasée)")
            if d["module"] not in modules:
                err.append(f"module inconnu ; valeurs admises : {', '.join(sorted(modules))}")
            corps = " ".join([d[k] for k in TEXTES[2:]] + [x for k in LISTES if k != "sources" for x in d[k]])
            mots = len(corps.split())
            if mots < MOTS_MIN:
                err.append(f"trop courte : {mots} mots, minimum {MOTS_MIN}")
        texte = json.dumps(d, ensure_ascii=False)
        for nom, motif in INTERDITS.items():
            m = re.search(motif, texte, re.I)
            if m:
                err.append(f"{nom} détecté : « {m.group(0)} »")
        if d.get("relu") is not True:
            d["_non_relue"] = True
        if err:
            erreurs += [f"{f.name} : {e}" for e in err]
        else:
            vus.add(d["slug"]); fiches.append(d)
    return fiches, erreurs


# ---------- chiffrement, même format que les pages en ligne ----------
def b32(code):
    c = re.sub(r"[^A-Z2-7]", "", code.upper())
    if len(c) != 26:
        sys.exit("Clé invalide dans cles-privees.json (26 caractères attendus)")
    return base64.b32decode(c + "=" * 6)

def b32e(raw):
    return base64.b32encode(raw).decode().rstrip("=")

def chiffrer(cle, clair):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    iv = os.urandom(12)
    return base64.b64encode(iv + AESGCM(cle).encrypt(iv, clair, None)).decode()

def dechiffrer(cle, bloc):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    d = base64.b64decode(bloc)
    return AESGCM(cle).decrypt(d[:12], d[12:], None)

def bloc_chiffre(page):
    return json.loads(re.search(r'<script type="application/json" id="d">(.*?)</script>', page, re.S).group(1))


ACCENT = {"SAP FI": "fi", "SAP CO": "co", "Immobilisations": "aa", "SAP MM-FI": "mm"}


def contenu_prive(d):
    e = html.escape
    def boite(titre, corps, cls=""):
        return f'<div class="box{cls}"><h2>{titre}</h2>{corps}</div>'
    def liste(v, tag="ul"):
        return f"<{tag}>" + "".join(f"<li>{e(x)}</li>" for x in v) + f"</{tag}>"
    paras = lambda v: "".join(f'<p style="margin-bottom:10px">{e(x)}</p>' for x in v)
    return ('<div id="lock">'
            + boite("Chemins SPRO", liste(d["spro"]))
            + boite("Le mécanisme", paras(d["mecanisme"]))
            + boite("Interactions avec l'usage key user", liste(d["cle_utilisateur"]))
            + boite("Les étapes", liste(d["etapes"], "ol"))
            + boite("À savoir", liste(d["a_savoir"]))
            + boite("Les pièges", liste(d["pieges"]), " trap")
            + boite("Cas pratique", f"<p>{e(d['cas'])}</p>")
            + boite("Pour vérifier", liste(d["controles"]))
            + boite("Transactions liées", f'<p class="where">{e(" · ".join(d["liees"]))}</p>')
            + boite("Sources", liste(d["sources"]))
            + "</div>")


def une_fois(motif, remplacement, texte):
    texte, n = re.subn(motif, lambda m: remplacement, texte, count=1, flags=re.S)
    if n != 1:
        sys.exit(f"Gabarit {MODELE} modifié : motif introuvable ({motif})")
    return texte


def page(modele, d, e_bloc, w_bloc, date):
    e = html.escape
    titre = e(f"{d['code']} : {d['titre']} | SAP FICO EXPERT")
    intro, url = e(d["intro"]), f"{URL}{d['slug']}.html"
    p = une_fois(r"<title>.*?</title>", f"<title>{titre}</title>", modele)
    for attr, val in [('name="description"', intro), ('property="og:title"', titre), ('property="og:description"', intro),
                      ('property="og:url"', url), ('name="twitter:title"', titre), ('name="twitter:description"', intro)]:
        p = une_fois(rf'<meta {attr} content="[^"]*">', f'<meta {attr} content="{val}">', p)
    p = une_fois(r'<link rel="canonical" href="[^"]*">', f'<link rel="canonical" href="{url}">', p)
    ld = {"@context": "https://schema.org", "@type": "Article", "headline": f"{d['code']} : {d['titre']}", "datePublished": date,
          "author": {"@type": "Person", "name": "Yacine Aouabed"}, "publisher": {"@type": "Organization", "name": "YAASAP"}}
    p = une_fois(r'<script type="application/ld\+json">.*?</script>',
                 '<script type="application/ld+json">' + json.dumps(ld, ensure_ascii=False).replace("<", "\\u003c") + "</script>", p)
    p = une_fois(r"<header>.*?</header>",
                 f'<header><div class="eyebrow">Fiche SAP FICO · {e(d["module"])}</div><h1><span class="code">{e(d["code"])}</span>{e(d["titre"])}</h1><p class="lede">{intro}</p></header>', p)
    p = une_fois(r'<body data-m="[a-z]+">', f'<body data-m="{ACCENT.get(d["module"], "fi")}">', p)  # couleur du module (thème app iPhone)
    p = une_fois(r'<p class="where">.*?</p>', f'<p class="where">{e(d["ou"])}</p>', p)
    resume = (f"La fiche complète contient {len(d['spro'])} chemins SPRO, le mécanisme expliqué, les interactions avec l'usage key user, "
              f"{len(d['etapes'])} étapes détaillées, {len(d['a_savoir'])} points à savoir, {len(d['pieges'])} pièges, un cas pratique, "
              "les contrôles à faire et les transactions liées.")
    p = une_fois(r"<p>La fiche complète contient.*?</p>", f"<p>{e(resume)}</p>", p)
    f, t, desc = ATLAS.get(d["module"], ATLAS_DEFAUT)
    p = une_fois(r'<div class="cta">.*?</div>',
                 f'<div class="cta"><b>Aller plus loin : {t}</b><p>{desc}</p><a class="b" href="{f}">Voir l\'Atlas</a><a class="s" href="formations.html">Tous les Atlas et le pack</a></div>', p)
    return une_fois(r'<script type="application/json" id="d">.*?</script>',
                    '<script type="application/json" id="d">' + json.dumps({"e": e_bloc, "w": w_bloc}) + "</script>", p)


def sitemap():
    entrees = entrees_catalogue(lire(SITE_DIR / "catalogue.html"))
    fixes = ["", "catalogue.html", "formations.html"] + sorted(p.name for p in SITE_DIR.glob("atlas_*.html"))
    urls = fixes + [h for h, _ in entrees]
    xml = ('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
           + "".join(f"<url><loc>{URL}{u}</loc></url>\n" for u in urls) + "</urlset>\n")
    (SITE_DIR / "sitemap.xml").write_text(xml, encoding="utf-8", newline="\n")
    print(f"sitemap.xml : {len(urls)} adresses")


def publier(dossier, chemin_cles):
    fiches, erreurs = controler(dossier)
    erreurs += [f"{d['slug']} : pas encore relue (mets \"relu\": true après relecture)" for d in fiches if d.get("_non_relue")]
    if erreurs:
        sys.exit("Rien n'est publié.\n- " + "\n- ".join(erreurs))
    chemin_cles = Path(chemin_cles).resolve()
    if SITE_DIR in chemin_cles.parents:
        sys.exit("Refus : cles-privees.json est dans le dépôt public. Déplace-le.")
    cles = json.loads(lire(chemin_cles))
    maitre = b32(cles["master"])
    modele = lire(SITE_DIR / MODELE)
    try:  # la clé maître chargée doit ouvrir une fiche déjà vendue
        ref = bloc_chiffre(modele)
        dechiffrer(dechiffrer(maitre, ref["w"]), ref["e"])
    except Exception:
        sys.exit("Refus : la clé maître de ce fichier n'ouvre pas les fiches en ligne. Mauvais cles-privees.json.")

    cat = lire(SITE_DIR / "catalogue.html")
    avant = sum(1 for h, _ in entrees_catalogue(cat) if "/" not in h)
    apres = avant + len(fiches)
    date = datetime.date.today().isoformat()
    pages, lignes = {}, ""
    for d in fiches:
        code = cles.setdefault("fiches", {}).get(d["slug"]) or b32e(os.urandom(16))
        cles["fiches"][d["slug"]] = code
        fk, clair = b32(code), contenu_prive(d).encode()
        eb, wb = chiffrer(fk, clair), chiffrer(maitre, fk)
        assert dechiffrer(fk, eb) == clair and dechiffrer(dechiffrer(maitre, wb), eb) == clair
        pages[d["slug"]] = page(modele, d, eb, wb, date)
        e = html.escape
        lignes += (f'<li><a href="{d["slug"]}.html"><span class="k">{e(d["module"])}</span>'
                   f'<b>{e(d["code"])} : {e(d["titre"])}</b><span class="i">{e(d["intro"])}</span></a></li>\n')
    debut = cat.index('<ul class="list">')
    fin = cat.index("</ul>", debut)
    cat = cat[:fin] + lignes + cat[fin:]

    # Les codes d'abord : une page publiée sans son code sauvegardé serait invendable à l'unité
    shutil.copy2(chemin_cles, chemin_cles.with_name(f"{chemin_cles.stem}.sauvegarde-{datetime.datetime.now():%Y%m%d-%H%M%S}.json"))
    chemin_cles.write_text(json.dumps(cles, indent=1), encoding="utf-8")
    for slug, contenu in pages.items():
        (SITE_DIR / f"{slug}.html").write_text(contenu, encoding="utf-8", newline="\n")
    (SITE_DIR / "catalogue.html").write_text(cat, encoding="utf-8", newline="\n")
    for nom in ["catalogue.html", "index.html", "site.js"]:
        p = SITE_DIR / nom
        s = p.read_bytes().decode("utf-8")
        p.write_bytes(re.sub(rf"\b{avant} (fiches|transactions et paramétrages)", rf"{apres} \1", s).encode("utf-8"))
    sitemap()
    print(f"{len(fiches)} fiche(s) ajoutée(s) : {avant} -> {apres}. Codes enregistrés dans {chemin_cles.name}.")
    if apres >= MENU_STRIPE_MAX - 20:
        print(f"ATTENTION : le menu Stripe « Fiche choisie » est limité à {MENU_STRIPE_MAX} options.")
    print("Reste à faire : vérifier avec git diff, pousser, puis resynchroniser le menu Stripe.")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("action", choices=["controler", "publier", "sitemap"])
    ap.add_argument("dossier", nargs="?")
    ap.add_argument("--cles")
    a = ap.parse_args()
    if a.action == "sitemap":
        sitemap()
    elif not a.dossier:
        ap.error("indique le dossier des brouillons")
    elif a.action == "controler":
        fiches, erreurs = controler(a.dossier)
        for d in fiches:
            print(f"OK   {d['slug']}" + ("  (à relire)" if d.get("_non_relue") else ""))
        for x in erreurs:
            print("KO  ", x)
        sys.exit(1 if erreurs else 0)
    elif not a.cles:
        ap.error("--cles est obligatoire pour publier")
    else:
        publier(a.dossier, a.cles)
