"""Abonnements annuels et essai gratuit, via l'API App Store Connect. Idempotent."""
import json, os, sys, time, urllib.request, urllib.error, jwt

GROUP = "22726131"
PREMIUM_M, PRO_M = "com.yaasap.sapfico.premium.mensuel", "com.yaasap.sapfico.pro.mensuel"
NEW = [
    {"productId": "com.yaasap.sapfico.premium.annuel", "name": "Premium annuel", "price": "24.99", "level": "premium",
     "loc": {"fr-FR": ("YAASAP Premium annuel", "Toutes les fiches et l'assistant IA, 1 an"),
             "en-US": ("YAASAP Premium yearly", "All sheets and the AI assistant, 1 year")}},
    {"productId": "com.yaasap.sapfico.pro.annuel", "name": "Pro annuel", "price": "89.99", "level": "pro",
     "loc": {"fr-FR": ("YAASAP Pro annuel", "Premium + specs et IA x5, 1 an"),
             "en-US": ("YAASAP Pro yearly", "Premium + specs and 5x AI, 1 year")}},
]
TRIAL_ON = [PREMIUM_M, "com.yaasap.sapfico.premium.annuel"]
NOTE = ("Yearly version of an existing subscription in the same group (same content as the monthly one, 12 months). "
        "To test: Premium tab, choose the yearly option and subscribe.")
kid, iss = os.environ["KEY_ID"], os.environ["ISSUER_ID"]
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{kid}.p8")).read()

def tok():
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})

def api(method, path, body=None, ok_fail=False):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    for attempt in range(4):
        req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + tok(), "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req) as r:
                raw = r.read(); return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            txt = e.read().decode()[:1500]
            if e.code == 429 or e.code >= 500:
                time.sleep(5 * (attempt + 1)); continue
            print(f"ERREUR {method} {path} : HTTP {e.code}\n{txt}")
            if ok_fail: return None
            sys.exit(1)
    sys.exit("trop d'échecs")

def all_pages(path):
    out, url = [], path
    while url:
        d = api("GET", url); out += d["data"]; url = d.get("links", {}).get("next")
    return out

subs = {s["attributes"]["productId"]: s for s in all_pages(f"/v1/subscriptionGroups/{GROUP}/subscriptions?limit=50")}
for pid, s in subs.items():
    a = s["attributes"]; print(f"{pid} : {a.get('state')} niveau {a.get('groupLevel')} ({a.get('subscriptionPeriod')})")
if os.environ.get("MODE") != "plans":
    sys.exit(0)

pro_m = subs[PRO_M]
av = api("GET", f"/v1/subscriptions/{pro_m['id']}/subscriptionAvailability", ok_fail=True)
territories = [t["id"] for t in all_pages(f"/v1/subscriptionAvailabilities/{av['data']['id']}/availableTerritories?limit=200")]
print("Pays :", len(territories))

for p in NEW:
    s = subs.get(p["productId"])
    if not s:
        s = api("POST", "/v1/subscriptions", {"data": {"type": "subscriptions", "attributes": {
            "name": p["name"], "productId": p["productId"], "subscriptionPeriod": "ONE_YEAR", "familySharable": False, "reviewNote": NOTE},
            "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": GROUP}}}}})["data"]
        print("Créé :", p["productId"], s["id"])
    sid = s["id"]
    have = {l["attributes"]["locale"] for l in api("GET", f"/v1/subscriptions/{sid}/subscriptionLocalizations")["data"]}
    for loc, (name, desc) in p["loc"].items():
        if loc not in have:
            api("POST", "/v1/subscriptionLocalizations", {"data": {"type": "subscriptionLocalizations",
                "attributes": {"locale": loc, "name": name, "description": desc},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}}}})
    if not api("GET", f"/v1/subscriptions/{sid}/subscriptionAvailability", ok_fail=True):
        api("POST", "/v1/subscriptionAvailabilities", {"data": {"type": "subscriptionAvailabilities",
            "attributes": {"availableInNewTerritories": True},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                              "availableTerritories": {"data": [{"type": "territories", "id": t} for t in territories]}}}})
        print("Disponibilité :", len(territories), "pays")
    have_t = {(x.get("relationships", {}).get("territory", {}).get("data") or {}).get("id")
              for x in all_pages(f"/v1/subscriptions/{sid}/prices?include=territory&limit=200")}
    if len(have_t) < 175:
        pts = all_pages(f"/v1/subscriptions/{sid}/pricePoints?filter[territory]=FRA&limit=200")
        pt = next((x for x in pts if x["attributes"]["customerPrice"] == p["price"]), None)
        if not pt: sys.exit(f"Prix {p['price']} introuvable en France")
        eq = all_pages(f"/v1/subscriptionPricePoints/{pt['id']}/equalizations?include=territory&limit=200")
        pairs = [("FRA", pt["id"])]
        for e in eq:
            terr = (e.get("relationships", {}).get("territory", {}).get("data") or {}).get("id")
            if terr and terr != "FRA": pairs.append((terr, e["id"]))
        pairs = [x for x in pairs if x[0] not in have_t]
        for terr, ppid in pairs:
            api("POST", "/v1/subscriptionPrices", {"data": {"type": "subscriptionPrices", "attributes": {"preserveCurrentPrice": False},
                "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                                  "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": ppid}},
                                  "territory": {"data": {"type": "territories", "id": terr}}}}})
        print("Prix", p["price"], "€ fixé dans", len(pairs), "pays")
    subs[p["productId"]] = s

# Niveaux : Pro (mensuel + annuel) au-dessus de Premium (mensuel + annuel)
levels = {PRO_M: 1, "com.yaasap.sapfico.pro.annuel": 1, PREMIUM_M: 2, "com.yaasap.sapfico.premium.annuel": 2}
for pid, lvl in levels.items():
    s = subs[pid]
    if s["attributes"].get("groupLevel") != lvl:
        api("PATCH", f"/v1/subscriptions/{s['id']}", {"data": {"type": "subscriptions", "id": s["id"], "attributes": {"groupLevel": lvl}}}, ok_fail=True)

# Nom affiché du Premium mensuel : « YAASAP Premium »
for l in api("GET", f"/v1/subscriptions/{subs[PREMIUM_M]['id']}/subscriptionLocalizations")["data"]:
    if l["attributes"].get("name") != "YAASAP Premium":
        api("PATCH", f"/v1/subscriptionLocalizations/{l['id']}", {"data": {"type": "subscriptionLocalizations", "id": l["id"],
            "attributes": {"name": "YAASAP Premium"}}}, ok_fail=True)
        print("Nom renommé :", l["attributes"].get("locale"))

# Essai gratuit 1 semaine sur Premium (mensuel et annuel)
for pid in TRIAL_ON:
    sid = subs[pid]["id"]
    have = {o["relationships"]["territory"]["data"]["id"] for o in all_pages(f"/v1/subscriptions/{sid}/introductoryOffers?limit=200&include=territory")
            if o.get("relationships", {}).get("territory", {}).get("data")}
    n = 0
    for t in territories:
        if t in have: continue
        r = api("POST", "/v1/subscriptionIntroductoryOffers", {"data": {"type": "subscriptionIntroductoryOffers",
            "attributes": {"duration": "ONE_WEEK", "offerMode": "FREE_TRIAL", "numberOfPeriods": 1},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}},
                              "territory": {"data": {"type": "territories", "id": t}}}}}, ok_fail=True)
        if r is None and n == 0 and not have:
            sys.exit("Essai gratuit refusé")
        n += 1
    print("Essai 7 jours :", pid, "+", n, "pays (déjà", len(have), ")")

print("=== État final")
for s in all_pages(f"/v1/subscriptionGroups/{GROUP}/subscriptions?limit=50"):
    a = s["attributes"]; print(f"{a['productId']} : {a.get('state')} niveau {a.get('groupLevel')}")
