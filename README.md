# SAP FICO EXPERT

Site de fiches, d'atlas et de modes opératoires SAP FI/CO édité par YAASAP, publié avec GitHub Pages : <https://yaasap.github.io/SAP-FICO-EXPERT/>.

## Contenu

- `index.html` : page d'accueil mobile (modules, recherche, outils, activités locales), lit `catalogue.html` pour les compteurs.
- Pages à la racine : atlas (`atlas_*.html`), `formations.html`, fiches (`yaasap_*.html` et autres).
- `sitemap-formations.xml` : plan du site pour les moteurs de recherche.
- `og-*.png`, `yaasap-logo.jpg` : visuels de partage et logo.
- `_archive/` : anciennes versions de pages et de plans du site, conservées sans être publiées (le dossier commence par un tiret bas, Jekyll l'ignore).

## Accès aux fiches payantes

Un seul mécanisme, sans serveur : un code d'accès chiffré, enregistré sur l'appareil du lecteur.

- `acces.html` : saisie du code et liste des fiches débloquées.
- `site.js` : navigation commune et ouverture des fiches chiffrées avec le code local.
- `catalogue.html` : liste des fiches, lue par `site.js`.
- `_archive/acces-email/` : ancien parcours par e-mail (`access.js`, `config.js`, `abonnement.html`, `lire.html`), jamais branché car il dépendait d'un service d'accès non versionné. Conservé pour mémoire, non publié.

## Fabriquer des fiches

`_atelier/fabrique.py` contrôle les brouillons, chiffre les fiches au format du site, met à jour le catalogue, les compteurs et le plan du site.

```
pip install cryptography
python _atelier/fabrique.py controler ../brouillons-fico
python _atelier/fabrique.py publier   ../brouillons-fico --cles ../cles-privees.json
```

Les brouillons (texte payant en clair) et `cles-privees.json` restent hors de ce dépôt. Une fiche n'est publiée que si elle porte `"relu": true`.

## Règles

- Ne jamais committer de clé secrète (Stripe, API, jetons) dans ce dépôt public.
- Les anciennes versions vont dans `_archive/`, pas à la racine, et pas avec un suffixe du type « (1) ».
