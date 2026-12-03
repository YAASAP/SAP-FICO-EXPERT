#!/usr/bin/env python3
"""Applique le thème « app iPhone » de l'accueil aux fiches, aux tips et au catalogue.
Ne touche ni au contenu, ni au bloc chiffré, ni aux scripts. Relançable sans risque."""
import re, sys, glob, pathlib
import hashlib
SITE = pathlib.Path(sys.argv[1])
CSSFILE = SITE/'theme-app.css'          # source unique : modifier ce fichier, puis relancer ce script (met à jour le ?v=)
VER = hashlib.md5(CSSFILE.read_bytes()).hexdigest()[:8]
idx = (SITE/'index.html').read_text(encoding='utf-8')
sprite_all = re.search(r'<svg[^>]*>.*?</svg>', idx[idx.find('<body'):], re.S).group(0)
open_tag = re.match(r'<svg[^>]*>', sprite_all).group(0)
syms = [re.search(rf'<symbol id="{i}".*?</symbol>', sprite_all, re.S).group(0) for i in ('i-home','i-grid','i-book','i-crown','i-user')]
SPRITE = open_tag + ''.join(syms) + '</svg>'
MOD = [('MM','mm'),('Immobilisations','aa'),('FI-AA','aa'),('CO','co'),('SAP CO','co'),('Tip','tip')]
def module(eyebrow):
    e = eyebrow or ''
    if e.startswith('Tip'):
        return 'tip'
    if 'MM-FI' in e: return 'mm'
    if 'Immobilisations' in e: return 'aa'
    if e.endswith('SAP CO'): return 'co'
    return 'fi'
def shell(up, current, prices):
    pre = '../' if up else ''
    def a(href, ico, lab, key):
        cur = ' aria-current="page"' if key == current else ''
        return f'<li><a href="{href}"{cur}><svg class="i"><use href="#{ico}"/></svg>{lab}</a></li>'
    prem = '#tarifs' if prices else pre + 'catalogue.html#tarifs'
    top = (f'<div class="apptop" data-th><a class="brand" href="{pre}index.html" aria-label="YAASAP FICO Expert, accueil">'
           '<span class="wm" aria-hidden="true">YAASAP</span><b>FICO <span>Expert</span></b></a>'
           f'<a class="me" href="{pre}acces.html" aria-label="Mon accès"><svg class="i"><use href="#i-user"/></svg></a></div>')
    dock = ('<nav class="dock" aria-label="Navigation du bas" data-th><ul>'
            + a(pre+'index.html','i-home','Accueil','home') + a(pre+'catalogue.html','i-grid','Catalogue','cat')
            + a(pre+'formations.html','i-book','Atlas','atlas') + a(prem,'i-crown','Premium','prem')
            + a(pre+'acces.html','i-user','Mon accès','acc') + '</ul></nav>')
    return top, dock
def process(path, up):
    h = path.read_text(encoding='utf-8'); o = h
    # idempotence : retire une pose précédente
    h = re.sub(r'<div class="apptop" data-th>.*?</div>\s*(?=<a class="(?:back|bk)"|<nav class="fs-bar")', '', h, flags=re.S) if 'data-th' in h else h
    h = re.sub(r'<nav class="dock"[^>]*data-th>.*?</nav>', '', h, flags=re.S)
    h = re.sub(r'<svg[^>]*data-th[^>]*>.*?</svg>', '', h, flags=re.S)
    h = re.sub(r'<meta name="theme-color"[^>]*>\n?', '', h)
    eb = re.search(r'<div class="eyebrow">([^<]*)</div>', h)
    isfiche = bool(eb and (eb.group(1).startswith('Fiche SAP FICO') or eb.group(1).startswith('Tip SAP FICO'))) or path.name == 'catalogue.html' or (up and path.name == 'index.html')
    if not isfiche: return None
    m = 'tip' if up else module(eb.group(1) if eb else '')
    pre = '../' if up else ''
    h = re.sub(r'<link rel="preconnect"[^>]*data-th>\n?', '', h)
    link = (f'<meta name="theme-color" content="#07101d">\n<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin data-th>\n'
            f'<link rel="stylesheet" href="{pre}theme-app.css?v={VER}" data-th>')
    styles = re.findall(r'<link rel="stylesheet" href="[^"]*theme-app\.css[^"]*" data-th>|<style[^>]*>.*?</style>', h, re.S)
    assert len(styles) == 1, (path, len(styles))
    h = h.replace(styles[0], link)
    body = re.search(r'<body[^>]*>', h).group(0)
    prices = 'class="prices"' in h
    if prices and 'id="tarifs"' not in h:
        h = h.replace('<div class="prices">', '<div class="prices" id="tarifs">', 1)
    key = 'cat' if (path.name == 'catalogue.html' or (not up and isfiche)) else ('home' if False else '')
    top, dock = shell(up, key, prices)
    spr = SPRITE.replace('<svg', '<svg data-th', 1)
    h = h.replace(body, f'<body data-m="{m}">\n{spr}', 1)
    anchor = re.search(r'<a class="(?:back|bk)"', h)
    assert anchor, path
    h = h[:anchor.start()] + top + '\n' + h[anchor.start():]
    foot = re.search(r'</footer>\s*</div>', h)
    assert foot, path
    h = h[:foot.end()] + '\n' + dock + h[foot.end():]
    path.write_text(h, encoding='utf-8', newline='\n')
    return m
done = {}
for f in sorted(SITE.glob('*.html')):
    r = process(f, False)
    if r: done[f.name] = r
for f in sorted((SITE/'tips-pieges').glob('*.html')):
    r = process(f, True)
    if r: done['tips-pieges/'+f.name] = r
import collections
print(len(done), 'pages', dict(collections.Counter(done.values())))
