"""Abonnement Pro : capture de vérification, note, puis soumission à Apple."""
import hashlib, json, os, sys, time, urllib.request, urllib.error, jwt

SUBS = os.environ.get("SUBS", "6850420636").split(",")
SHOT = os.environ.get("SHOT", "_ios/review/pro_paywall.png")
SUBMIT = os.environ.get("SUBMIT", "1") == "1"
NOTE = ("YAASAP Pro is a higher tier in the same subscription group as Premium. It includes everything in Premium plus a "
        "specification generator (Home > Spécifications: functional, technical, configuration specs and test plans, exportable as PDF) "
        "and larger AI quotas (300 questions and 1,500 explanations per month instead of 60 and 300). To test: Premium tab > "
        "\"Passer à Pro\"; then Home > Spécifications, choose SF, enter a subject and tap \"Générer le livrable\".")
kid, iss = os.environ["KEY_ID"], os.environ["ISSUER_ID"]
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{kid}.p8")).read()

def tok():
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})

def api(method, path, body=None, ok_fail=False):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read(); return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print(f"ERREUR {method} {path} : HTTP {e.code}\n{e.read().decode()[:2000]}")
        if ok_fail: return None
        sys.exit(1)

def state(SUB):
    s = api("GET", f"/v1/subscriptions/{SUB}")["data"]["attributes"]
    print("Abonnement Pro :", s.get("state"), "| note :", bool(s.get("reviewNote")))
    return s

def count(path):
    n, url = 0, path
    while url:
        d = api("GET", url, ok_fail=True)
        if not d: return -1
        n += len(d["data"]) if isinstance(d["data"], list) else 1
        url = d.get("links", {}).get("next")
    return n

def run(SUB):
    a = api("GET", f"/v1/subscriptions/{SUB}")["data"]["attributes"]
    print("Diag", SUB, json.dumps(a, ensure_ascii=False))
    print("Diag prix :", count(f"/v1/subscriptions/{SUB}/prices?limit=200"),
          "| dispo :", count(f"/v1/subscriptions/{SUB}/subscriptionAvailability"),
          "| essais :", count(f"/v1/subscriptions/{SUB}/introductoryOffers?limit=200"),
          "| capture :", count(f"/v1/subscriptions/{SUB}/appStoreReviewScreenshot"))
    if os.environ.get("DIAG") == "1":
        return
    state(SUB)
    for l in api("GET", f"/v1/subscriptions/{SUB}/subscriptionLocalizations")["data"]:
        print("Localisation :", l["attributes"].get("locale"), l["attributes"].get("name"), l["attributes"].get("state"))

    # Note de vérification (garde celle déjà saisie)
    if not state(SUB).get("reviewNote"):
        api("PATCH", f"/v1/subscriptions/{SUB}", {"data": {"type": "subscriptions", "id": SUB, "attributes": {"reviewNote": NOTE}}})

    # Capture : remplace l'éventuelle capture existante
    old = api("GET", f"/v1/subscriptions/{SUB}/appStoreReviewScreenshot", ok_fail=True)
    if old and old.get("data"):
        api("DELETE", f"/v1/subscriptionAppStoreReviewScreenshots/{old['data']['id']}")
    data = open(SHOT, "rb").read()
    r = api("POST", "/v1/subscriptionAppStoreReviewScreenshots", {"data": {"type": "subscriptionAppStoreReviewScreenshots",
            "attributes": {"fileName": "pro_paywall.png", "fileSize": len(data)},
            "relationships": {"subscription": {"data": {"type": "subscriptions", "id": SUB}}}}})["data"]
    for op in r["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]: op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], method=op["method"], data=chunk,
                                     headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
        urllib.request.urlopen(req).read()
    api("PATCH", f"/v1/subscriptionAppStoreReviewScreenshots/{r['id']}", {"data": {"type": "subscriptionAppStoreReviewScreenshots",
        "id": r["id"], "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    print("Capture envoyée")
    for _ in range(20):
        a = api("GET", f"/v1/subscriptionAppStoreReviewScreenshots/{r['id']}")["data"]["attributes"]
        st = (a.get("assetDeliveryState") or {}).get("state")
        print("Capture :", st)
        if st in ("COMPLETE", "FAILED"): break
        time.sleep(6)

    s = state(SUB)
    if s.get("state") == "READY_TO_SUBMIT" and SUBMIT:
        res = api("POST", "/v1/subscriptionSubmissions", {"data": {"type": "subscriptionSubmissions",
                  "relationships": {"subscription": {"data": {"type": "subscriptions", "id": SUB}}}}}, ok_fail=True)
        if res: print("::notice::Abonnement Pro soumis à Apple")
        time.sleep(5); state(SUB)
    else:
        print("Non soumis (état", s.get("state"), ", SUBMIT =", SUBMIT, ")")

for sub in SUBS:
    run(sub.strip())
