#!/usr/bin/env python3
"""Product Page Optimization (A/B test of the App Store page) through the App Store Connect API.

  asc_ppo.py ppo-report   lists experiments, their treatments, locales and screenshots, and review submissions
  asc_ppo.py ppo-create   creates the test below (not started, not submitted) if it does not exist yet
  asc_ppo.py ppo-submit   sends the test to App Review (a test can only start once Apple accepts it)
  asc_ppo.py ppo-start    starts the accepted test, so App Store visitors begin to see the treatment

The test: treatment "Sken první" shows the same, already approved screenshots in another order,
with the scan screen ("Take a photo of the receipt, the rest fills in itself") first, in every
localization. Screenshots come from AppStore/site/shots/<lang>/ in the checkout. Screenshots must
never mention a price, "free" or discounts (Guideline 2.3.7).

Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, like asc_capability.py.
"""
import hashlib, json, os, sys, urllib.error, urllib.request
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import asc_capability as asc

APP = "6839827530"
NAME = "Prvni screenshot: sken uctenky"
TREATMENT = "Sken první"
TRAFFIC = 50  # percent of App Store visitors that take part; split between the original and the treatment
ORDER = ["3-scan", "1-list", "2-detail", "4-folder", "6-list-dark"]
SHOTS = os.path.join(os.path.dirname(__file__), "../../AppStore/site/shots")
DISPLAY = "APP_IPHONE_67"  # 1320x2868


def call(method, path, body=None, raw=None, headers=None, url=None):
    req = urllib.request.Request(url or "https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=raw if raw is not None else (json.dumps(body).encode() if body else None),
                                 headers=headers or {"Authorization": "Bearer " + asc.token(),
                                                     "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as res:
            data = res.read()
            return json.loads(data) if data and res.status != 204 and not url else {}
    except urllib.error.HTTPError as err:
        text = err.read().decode()[:1500]
        print(f"!! {method} {path or url} -> {err.code}: {text}")
        return {"error": err.code, "text": text}


def must(res):
    if "error" in res:
        sys.exit(1)
    return res


def lang_for(locale):
    lang = locale.split("-")[0]
    return lang if os.path.isdir(os.path.join(SHOTS, lang)) else "en"


def experiments():
    return call("GET", f"/v1/apps/{APP}/appStoreVersionExperimentsV2?limit=50").get("data", [])


def ours():
    for e in experiments():
        if e["attributes"]["name"] == NAME:
            return e
    return None


def live_locales():
    versions = call("GET", f"/v1/apps/{APP}/appStoreVersions?limit=10")["data"]
    live = [v for v in versions if v["attributes"].get("appStoreState") == "READY_FOR_SALE"] or versions
    v = live[0]
    print("version", v["attributes"]["versionString"], v["attributes"].get("appStoreState"))
    return [l["attributes"]["locale"] for l in
            call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations?limit=50")["data"]]


def report():
    for e in experiments():
        print("experiment", e["id"], e["attributes"])
        for t in call("GET", f"/v2/appStoreVersionExperiments/{e['id']}/appStoreVersionExperimentTreatments?limit=10").get("data", []):
            print("  treatment", t["id"], t["attributes"].get("name"))
            for tl in call("GET", f"/v1/appStoreVersionExperimentTreatments/{t['id']}/appStoreVersionExperimentTreatmentLocalizations?limit=50").get("data", []):
                names = []
                for s in call("GET", f"/v1/appStoreVersionExperimentTreatmentLocalizations/{tl['id']}/appScreenshotSets?limit=10").get("data", []):
                    shots = call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=20").get("data", [])
                    names += [(x["attributes"]["fileName"], (x["attributes"].get("assetDeliveryState") or {}).get("state")) for x in shots]
                print("   ", tl["attributes"]["locale"], names)
    print("--- review submissions")
    for r in call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&limit=20").get("data", []):
        print(r["id"], r["attributes"])


def upload(set_id, path):
    data = open(path, "rb").read()
    res = must(call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}}))
    shot = res["data"]
    for op in shot["attributes"]["uploadOperations"]:
        part = data[op["offset"]:op["offset"] + op["length"]]
        must(call(op["method"], None, raw=part, url=op["url"],
                  headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])}))
    must(call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}))


def create():
    exp = ours()
    if exp:
        print("already exists", exp["id"], exp["attributes"])
    else:
        exp = must(call("POST", "/v2/appStoreVersionExperiments", {"data": {"type": "appStoreVersionExperiments",
            "attributes": {"name": NAME, "trafficProportion": TRAFFIC, "platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}))["data"]
        print("created experiment", exp["id"])
    treatments = call("GET", f"/v2/appStoreVersionExperiments/{exp['id']}/appStoreVersionExperimentTreatments?limit=10").get("data", [])
    treatment = next((t for t in treatments if t["attributes"].get("name") == TREATMENT), None)
    if not treatment:
        treatment = must(call("POST", "/v1/appStoreVersionExperimentTreatments", {"data": {
            "type": "appStoreVersionExperimentTreatments", "attributes": {"name": TREATMENT},
            "relationships": {"appStoreVersionExperimentV2": {"data": {"type": "appStoreVersionExperiments", "id": exp["id"]}}}}}))["data"]
        print("created treatment", treatment["id"])
    done = {tl["attributes"]["locale"]: tl for tl in call("GET",
            f"/v1/appStoreVersionExperimentTreatments/{treatment['id']}/appStoreVersionExperimentTreatmentLocalizations?limit=50").get("data", [])}
    for locale in live_locales():
        tl = done.get(locale)
        if not tl:
            tl = must(call("POST", "/v1/appStoreVersionExperimentTreatmentLocalizations", {"data": {
                "type": "appStoreVersionExperimentTreatmentLocalizations", "attributes": {"locale": locale},
                "relationships": {"appStoreVersionExperimentTreatment": {"data": {
                    "type": "appStoreVersionExperimentTreatments", "id": treatment["id"]}}}}}))["data"]
        sets = call("GET", f"/v1/appStoreVersionExperimentTreatmentLocalizations/{tl['id']}/appScreenshotSets?limit=10").get("data", [])
        s = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == DISPLAY), None)
        existing = call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=20").get("data", []) if s else []
        if existing:
            # ASC copies the original page's screenshots into a new treatment: only put them in the test's order.
            rank = lambda x: next((i for i, k in enumerate(ORDER) if k in (x["attributes"]["fileName"] or "")), 99)
            ids = [{"type": "appScreenshots", "id": x["id"]} for x in sorted(existing, key=rank)]
            must(call("PATCH", f"/v1/appScreenshotSets/{s['id']}/relationships/appScreenshots", {"data": ids}))
            print("ordered", locale)
            continue
        if not s:
            s = must(call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": DISPLAY},
                "relationships": {"appStoreVersionExperimentTreatmentLocalization": {"data": {
                    "type": "appStoreVersionExperimentTreatmentLocalizations", "id": tl["id"]}}}}}))["data"]
        lang = lang_for(locale)
        for key in ORDER:
            upload(s["id"], os.path.join(SHOTS, lang, f"{lang}-{key}.jpg"))
        print("uploaded", locale, "from", lang)
    report()


def submit():
    exp = ours() or sys.exit("experiment not found, run ppo-create first")
    subs = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&limit=20").get("data", [])
    open_ = [r for r in subs if r["attributes"]["state"] == "READY_FOR_REVIEW"]
    sub = open_[0] if open_ else must(call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
        "attributes": {"platform": "IOS"}, "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}))["data"]
    must(call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersionExperimentV2": {"data": {"type": "appStoreVersionExperiments", "id": exp["id"]}}}}}))
    res = must(call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions",
        "id": sub["id"], "attributes": {"submitted": True}}}))
    print("submitted", sub["id"], res["data"]["attributes"])


def set_started(value):
    exp = ours() or sys.exit("experiment not found")
    print("state before", exp["attributes"].get("state"))
    res = must(call("PATCH", f"/v2/appStoreVersionExperiments/{exp['id']}", {"data": {
        "type": "appStoreVersionExperiments", "id": exp["id"], "attributes": {"started": value}}}))
    print("now", res["data"]["attributes"])


if __name__ == "__main__":
    {"ppo-report": report, "ppo-create": create, "ppo-submit": submit,
     "ppo-start": lambda: set_started(True)}[sys.argv[1]]()
