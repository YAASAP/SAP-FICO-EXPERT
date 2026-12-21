"""Rend les fiches « touchables » : étapes, légendes numérotées, pièges et astuces deviennent des liens
yaasap://ask?l=<libellé>. L'app intercepte ces liens (sans JavaScript) et demande à l'assistant IA
d'expliquer l'élément dans le contexte de la fiche.

tapify(html)   : ajoute les liens (idempotent).
retarget(html) : recalcule chaque lien à partir de son texte (après traduction).
"""
import html as H
import re
from urllib.parse import quote

CSS = ('<style>.fx a.tap{color:inherit;text-decoration:underline dotted;text-decoration-color:#0a6ed1;'
       'text-underline-offset:3px;text-decoration-thickness:2px}.fx a.tap:after{content:" ⓘ";font-size:.8em;opacity:.55}'
       '.fx .taphint{font-size:.85em;opacity:.75;margin:-4px 0 12px}</style>')
HINT = '<p class="taphint">👆 Touchez un élément souligné : l\'assistant IA l\'explique en détail.</p>'


def _plain(inner):
    return re.sub(r"\s+", " ", H.unescape(re.sub(r"<[^>]+>", "", inner))).strip()


def href(inner):
    return "yaasap://ask?l=" + quote(_plain(inner)[:200], safe="")


def link(inner):
    return f'<a class="tap" href="{href(inner)}">{inner}</a>'


def tapify(s):
    if 'class="tap"' in s:
        return s
    s = re.sub(r'(<div class="step"><b>[^<]*</b><span>)(.*?)(</span></div>)', lambda m: m[1] + link(m[2]) + m[3], s)
    s = re.sub(r'(<ol class="lg">)(.*?)(</ol>)', lambda m: m[1] + re.sub(
        r'(<li><b>[^<]*</b><span>)(.*?)(</span></li>)', lambda n: n[1] + link(n[2]) + n[3], m[2]) + m[3], s, flags=re.S)
    s = re.sub(r'(<div class="tip[^"]*">)(.*?)(</div>)', lambda m: m[1] + link(m[2]) + m[3], s)
    # transactions du titre : chaque code devient touchable
    s = re.sub(r'(<h1><span class="code">)(.*?)(</span>)', lambda m: m[1] + " · ".join(
        link(c.strip()) for c in m[2].split("·")) + m[3], s, count=1)
    s = re.sub(r'(<p class="rel">)([^<]*)(</p>)', lambda m: m[1] + " · ".join(
        link(c.strip()) for c in m[2].split("·") if c.strip()) + m[3], s)
    s = s.replace("</style>", "</style>" + CSS, 1)
    s = re.sub(r'(<p class="goal">.*?</p>)', lambda m: m[1] + HINT, s, count=1)
    return s


def retarget(s):
    return re.sub(r'<a class="tap" href="[^"]*">(.*?)</a>', lambda m: link(m[1]), s, flags=re.S)
