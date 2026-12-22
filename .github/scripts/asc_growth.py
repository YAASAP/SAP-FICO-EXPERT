"""Croissance : code promo 1 mois offert, codes à usage unique ESN, texte promotionnel, rapports d'analyse."""
import json, os, sys, time, urllib.request, urllib.error, jwt

APP = "6831953712"
PREMIUM_M = "com.yaasap.sapfico.premium.mensuel"
CUSTOM_CODE = "LINKEDIN1MOIS"
PROMO = {
    "fr-FR": "Nouveau : Error Scanner. Photographiez une erreur SAP, obtenez la cause et la correction. 148 fiches FI/CO illustrées, assistant IA, notes SAP. Essai gratuit 7 jours.",
    "en-US": "New: Error Scanner. Snap an SAP error, get the cause and the fix. 148 illustrated FI/CO sheets, AI assistant and SAP Notes. 7-day free trial.",
}
kid, iss = os.environ["KEY_ID"], os.environ["ISSUER_ID"]
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{kid}.p8")).read()

def tok():
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})

def api(method, path, body=None, ok_fail=False, raw=False, accept="application/json"):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok(), "Content-Type": "application/json", "Accept": accept})
    try:
        with urllib.request.urlopen(req) as r:
            b = r.read()
            return b if raw else (json.loads(b) if b else {})
    except urllib.error.HTTPError as e:
        print(f"ERREUR {method} {path} : HTTP {e.code}\n{e.read().decode()[:1500]}")
        if ok_fail: return None
        sys.exit(1)

def pages(path):
    out, url = [], path
    while url:
        d = api("GET", url); out += d["data"]; url = d.get("links", {}).get("next")
    return out

# 1. Texte promotionnel (version en vente et version en vérification)
for v in api("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=3")["data"]:
    if v["attributes"].get("appStoreState") not in ("READY_FOR_SALE", "WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_DEVELOPER_RELEASE"): continue
    for loc in api("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
        l = loc["attributes"]["locale"]
        text = PROMO["fr-FR"] if l.startswith("fr") else PROMO["en-US"]
        r = api("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"promotionalText": text}}}, ok_fail=True)
        print("Texte promo", v["attributes"]["versionString"], l, "OK" if r is not None else "refusé")

# 2. Rapports d'analyse quotidiens
reqs = api("GET", f"/v1/apps/{APP}/analyticsReportRequests", ok_fail=True)
if reqs is not None and not any(x["attributes"].get("accessType") == "ONGOING" for x in reqs["data"]):
    api("POST", "/v1/analyticsReportRequests", {"data": {"type": "analyticsReportRequests", "attributes": {"accessType": "ONGOING"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    print("Rapports d'analyse activés")
else:
    print("Rapports d'analyse : déjà actifs" if reqs else "Rapports d'analyse : lecture impossible")

# 3. Offre « 1 mois offert » sur Premium mensuel
sub = next(s for s in pages("/v1/subscriptionGroups/22726131/subscriptions?limit=50") if s["attributes"]["productId"] == PREMIUM_M)
sid = sub["id"]
offers = api("GET", f"/v1/subscriptions/{sid}/offerCodes?limit=50")["data"]
offer = next((o for o in offers if o["attributes"]["name"] == "1 mois offert"), None)
if not offer:
    av = api("GET", f"/v1/subscriptions/{sid}/subscriptionAvailability")["data"]["id"]
    terr = [t["id"] for t in pages(f"/v1/subscriptionAvailabilities/{av}/availableTerritories?limit=200")]
    inc = [{"type": "subscriptionOfferCodePrices", "id": f"${{p{i}}}",
            "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for i, t in enumerate(terr)]
    offer = api("POST", "/v1/subscriptionOfferCodes", {"data": {"type": "subscriptionOfferCodes", "attributes": {
        "name": "1 mois offert", "customerEligibilities": ["NEW", "EXPIRED"], "offerEligibility": "REPLACE_INTRO_OFFERS",
        "offerMode": "FREE_TRIAL", "duration": "ONE_MONTH", "numberOfPeriods": 1},
        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                          "prices": {"data": [{"type": "subscriptionOfferCodePrices", "id": x["id"]} for x in inc]}}},
        "included": inc})["data"]
    print("Offre créée :", offer["id"])
oid = offer["id"]
customs = api("GET", f"/v1/subscriptionOfferCodes/{oid}/customCodes?limit=50")["data"]
if not any(c["attributes"].get("customCode") == CUSTOM_CODE for c in customs):
    api("POST", "/v1/subscriptionOfferCodeCustomCodes", {"data": {"type": "subscriptionOfferCodeCustomCodes", "attributes": {
        "customCode": CUSTOM_CODE, "numberOfCodes": 1000, "expirationDate": "2027-06-30"},
        "relationships": {"offerCode": {"data": {"type": "subscriptionOfferCodes", "id": oid}}}}})
    print("Code", CUSTOM_CODE, "créé (1 000 utilisations, jusqu'au 30/06/2027)")
ones = api("GET", f"/v1/subscriptionOfferCodes/{oid}/oneTimeUseCodes?limit=50")["data"]
if not ones:
    api("POST", "/v1/subscriptionOfferCodeOneTimeUseCodes", {"data": {"type": "subscriptionOfferCodeOneTimeUseCodes", "attributes": {
        "numberOfCodes": 500, "expirationDate": "2027-06-15"},
        "relationships": {"offerCode": {"data": {"type": "subscriptionOfferCodes", "id": oid}}}}})
    print("500 codes à usage unique demandés")
    time.sleep(60)
    ones = api("GET", f"/v1/subscriptionOfferCodes/{oid}/oneTimeUseCodes?limit=50")["data"]
for o in ones:
    csv = api("GET", f"/v1/subscriptionOfferCodeOneTimeUseCodes/{o['id']}/values", ok_fail=True, raw=True, accept="text/csv")
    if csv:
        os.makedirs("out", exist_ok=True)
        open("out/codes_esn.csv", "wb").write(csv)
        print("Codes ESN prêts :", csv.decode().count("\n"), "lignes")
print("Lien :", f"https://apps.apple.com/redeem?ctx=offercodes&id={APP}&code={CUSTOM_CODE}")
