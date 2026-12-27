"""Remplace la version en attente (1.0.5) par la 1.0.6 et la soumet à Apple, via l'API App Store Connect.
Mode "check" : lecture seule. Mode "submit" : retire, renomme, attache le build, met à jour les nouveautés, soumet."""
import json, os, sys, time, urllib.request, urllib.error, jwt

APP = "6831953712"
OLD, NEW = os.environ.get("OLD", "1.0.7"), os.environ.get("NEW", "1.0.8")
PRO_SUB = "6850420636"
MODE = os.environ.get("MODE", "check")
WHATS_NEW_108 = {
    "fr-FR": "• Nouveau design : thème clair, accueil « Votre espace de travail », onglets Accueil, Fiches, Scanner et Favoris.\n"
             "• Pages modules FI-GL, FI-AP, FI-AR et FI-AA : transactions, paramétrage, dépannage et processus.\n"
             "• Fiches redessinées avec « Demander à l'IA » et « Ajouter aux favoris ».\n"
             "• Reprenez votre dernière fiche depuis l'accueil.\n"
             "• Icône « Bonne année 2027 » à activer depuis l'accueil.",
    "en-US": "• New design: light theme, 'Your workspace' home, Home, Sheets, Scanner and Favorites tabs.\n"
             "• FI-GL, FI-AP, FI-AR and FI-AA module pages: transactions, configuration, troubleshooting and processes.\n"
             "• Redesigned sheets with 'Ask the AI' and 'Add to favorites'.\n"
             "• Pick up your last sheet from the home screen.\n"
             "• 'Happy New Year 2027' app icon, available from the home screen.",
}
WHATS_NEW_107 = {
    "fr-FR": "• Formules annuelles : Premium et Pro à l'année, jusqu'à 30 % moins cher que le mensuel.\n"
             "• Essai gratuit de 7 jours sur Premium.\n"
             "• Offre Pro : 300 questions IA, 1 500 explications par mois et générateur de spécifications.\n"
             "• Améliorations de l'assistant IA et de l'Error Scanner.",
    "en-US": "• Yearly plans: Premium and Pro billed yearly, up to 30% cheaper than monthly.\n"
             "• 7-day free trial on Premium.\n"
             "• Pro plan: 300 AI questions, 1,500 explanations per month and the specification generator.\n"
             "• AI assistant and Error Scanner improvements.",
}
WHATS_NEW_106 = {
    "fr-FR": "• Error Scanner : photographiez une erreur SAP. L'app lit le message sur l'iPhone, masque les données sensibles et donne la cause, la correction et les fiches liées.\n"
             "• Fiches interactives : touchez un élément souligné, l'assistant IA l'explique en détail.\n"
             "• Générateur de spécifications (SF, ST, SP, cahier de tests), exportable en PDF.\n"
             "• Nouveau thème Processus : achat, vente, immobilisations, clôture.",
    "en-US": "• Error Scanner: take a photo of an SAP error. The app reads the message on your iPhone, masks sensitive data and gives the cause, the fix and related sheets.\n"
             "• Interactive sheets: tap an underlined item and the AI assistant explains it in detail.\n"
             "• Specification generator (functional, technical, configuration specs and test plans), exportable as PDF.\n"
             "• New Processes theme: purchasing, sales, fixed assets, closing.",
}

WHATS_NEW = {"1.0.8": WHATS_NEW_108, "1.0.7": WHATS_NEW_107}.get(NEW, WHATS_NEW_106)
kid, iss = os.environ["KEY_ID"], os.environ["ISSUER_ID"]
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{kid}.p8")).read()

def tok():
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})

def api(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"ERREUR {method} {path} : HTTP {e.code}\n{e.read().decode()[:1500]}")
        sys.exit(1)

def versions():
    return api("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=5")["data"]

def show():
    for v in versions():
        a = v["attributes"]
        print(f"Version {a['versionString']} : {a.get('appStoreState')} / {a.get('appVersionState')}")
    for s in api("GET", f"/v1/reviewSubmissions?filter[app]={APP}&limit=10")["data"]:
        print(f"Soumission {s['id']} : {s['attributes'].get('state')}")
    sub = api("GET", f"/v1/subscriptions/{PRO_SUB}")["data"]["attributes"]
    print(f"Abonnement Pro : {sub.get('state')}")

print("=== État initial"); show()
if MODE not in ("submit", "cancel"):
    sys.exit(0)

# 1. Retirer la soumission en attente
for s in api("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[state]=WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES")["data"]:
    print("Retrait de la soumission", s["id"])
    api("PATCH", f"/v1/reviewSubmissions/{s['id']}", {"data": {"type": "reviewSubmissions", "id": s["id"], "attributes": {"canceled": True}}})

if MODE == "cancel":
    time.sleep(30); print("=== Après retrait"); show(); sys.exit(0)

# 2. Attendre que la version soit modifiable
def editable():
    for v in versions():
        if v["attributes"]["versionString"] in (OLD, NEW) and v["attributes"].get("appStoreState") in (
                "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
            return v
    return None
v = editable()
if not v and not any(x["attributes"]["versionString"] == NEW for x in versions()):
    api("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": NEW},
        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    print("Version", NEW, "créée")
for _ in range(60):
    v = editable()
    if v: break
    time.sleep(10)
if not v:
    print("La version n'est pas devenue modifiable."); show(); sys.exit(1)
vid = v["id"]
print("Version modifiable :", v["attributes"]["versionString"], v["attributes"]["appStoreState"])

# 3. Renommer en 1.0.6
if v["attributes"]["versionString"] != NEW:
    api("PATCH", f"/v1/appStoreVersions/{vid}", {"data": {"type": "appStoreVersions", "id": vid, "attributes": {"versionString": NEW}}})
    print("Version renommée en", NEW)

# 4. Build 1.0.6 le plus récent, traité
build = None
for _ in range(90):
    d = api("GET", f"/v1/builds?filter[app]={APP}&filter[preReleaseVersion.version]={NEW}&sort=-uploadedDate&limit=1")["data"]
    if d and d[0]["attributes"].get("processingState") == "VALID":
        build = d[0]; break
    print("Build en traitement chez Apple…", d[0]["attributes"].get("processingState") if d else "absent")
    time.sleep(20)
if not build:
    print("Aucun build 1.0.6 traité."); sys.exit(1)
api("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})
print("Build attaché :", build["attributes"]["version"])

# 5. Nouveautés
for loc in api("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]:
    lang = loc["attributes"]["locale"]
    text = WHATS_NEW.get(lang) or (WHATS_NEW["en-US"] if lang.startswith("en") else WHATS_NEW["fr-FR"])
    api("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}}})
    print("Nouveautés mises à jour :", lang)

# 6. Soumettre
open_subs = api("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[state]=READY_FOR_REVIEW")["data"]
if open_subs:
    sid = open_subs[0]["id"]
else:
    sid = api("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
              "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})["data"]["id"]
items = api("GET", f"/v1/reviewSubmissions/{sid}/items")["data"]
if not items:
    api("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
api("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
print("::notice::Version", NEW, "envoyée pour vérification")
time.sleep(10)
print("=== État final"); show()
