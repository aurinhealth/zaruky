#!/usr/bin/env python3
"""Prepares and submits a new App Store version through the App Store Connect API.

  asc_release.py release-report    lists versions, builds, screenshots, "What's New", tests and review submissions
  asc_release.py release-prepare   creates the version from project.yml if needed, sets "What's New" from
                                   AppStore/whats-new.json, replaces the screenshots with AppStore/site/shots
                                   and attaches the newest processed build. Nothing goes to Apple yet.
  asc_release.py release-headers   replaces the product page header in every language with AppStore/site/shots/header
  asc_release.py release-submit    stops a running product page test and submits the version to App Review

Screenshots must never mention a price, "free" or discounts (Guideline 2.3.7).
Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, like asc_capability.py.
"""
import hashlib, json, os, re, sys, time, urllib.error, urllib.request
from datetime import datetime, timezone
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import asc_capability as asc

APP = "6839827530"
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../..")
SHOTS = os.path.join(ROOT, "AppStore/site/shots")
ORDER = ["1-list", "2-detail", "3-scan", "4-folder", "6-list-dark"]
DISPLAY = "APP_IPHONE_67"  # 1320x2868
VERSION = re.search(r'MARKETING_VERSION:\s*"?([\d.]+)', open(os.path.join(ROOT, "project.yml")).read()).group(1)
EDITABLE = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")


def call(method, path, body=None, raw=None, headers=None, url=None, quiet=False):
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
        if not quiet:
            print(f"!! {method} {path or 'upload'} -> {err.code}: {text}")
        return {"error": err.code, "text": text}


def must(res):
    if "error" in res:
        sys.exit(1)
    return res


def get(path):
    return must(call("GET", path))["data"]


def lang_for(locale):
    lang = locale.split("-")[0]
    return lang if os.path.isdir(os.path.join(SHOTS, lang)) else "en"


def versions():
    return get(f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=10")


def target():
    return next((v for v in versions() if v["attributes"]["versionString"] == VERSION), None)


def localizations(version_id):
    return get(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations?limit=50")


def screenshot_set(loc_id):
    sets = get(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets?limit=50")
    s = next((x for x in sets if x["attributes"]["screenshotDisplayType"] == DISPLAY), None)
    return s, (get(f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=20") if s else []), sets


def newest_build():
    builds = get(f"/v1/builds?filter[app]={APP}&filter[preReleaseVersion.version]={VERSION}&sort=-uploadedDate&limit=5")
    for b in builds:
        print("build", b["attributes"]["version"], b["attributes"]["processingState"], b["attributes"]["uploadedDate"])
    ok = [b for b in builds if b["attributes"]["processingState"] == "VALID" and not b["attributes"].get("expired")]
    return ok[0] if ok else None


def tests():
    return get(f"/v1/apps/{APP}/appStoreVersionExperimentsV2?limit=50")


def report():
    for v in versions():
        a = v["attributes"]
        print("version", a["versionString"], a.get("appVersionState") or a.get("appStoreState"), a.get("releaseType"), v["id"])
    newest_build()
    v = target()
    if v:
        b = call("GET", f"/v1/appStoreVersions/{v['id']}/build", quiet=True).get("data")
        print("attached build:", b and b["attributes"]["version"])
        for loc in localizations(v["id"]):
            s, shots, sets = screenshot_set(loc["id"])
            print(loc["attributes"]["locale"], [x["attributes"]["screenshotDisplayType"] for x in sets],
                  [(x["attributes"]["fileName"], (x["attributes"].get("assetDeliveryState") or {}).get("state")) for x in shots],
                  repr(loc["attributes"].get("whatsNew")))
    for e in tests():
        print("test", e["id"], e["attributes"])
    for r in get(f"/v1/reviewSubmissions?filter[app]={APP}&limit=20"):
        print("submission", r["id"], r["attributes"])


def upload(set_id, path):
    data = open(path, "rb").read()
    shot = must(call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}}))["data"]
    for op in shot["attributes"]["uploadOperations"]:
        must(call(op["method"], None, raw=data[op["offset"]:op["offset"] + op["length"]], url=op["url"],
                  headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])}))
    must(call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}))


def prepare():
    news = json.load(open(os.path.join(ROOT, "AppStore/whats-new.json")))
    v = target()
    if not v:
        v = must(call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}))["data"]
        print("created version", VERSION, v["id"])
    state = v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")
    if state not in EDITABLE:
        sys.exit(f"version {VERSION} can't be edited: {state}")
    for loc in localizations(v["id"]):
        locale = loc["attributes"]["locale"]
        lang = lang_for(locale)
        must(call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": news[lang]}}}))
        s, shots, _ = screenshot_set(loc["id"])
        files = [os.path.join(SHOTS, lang, f"{lang}-{k}.jpg") for k in ORDER]
        sums = [hashlib.md5(open(f, "rb").read()).hexdigest() for f in files]
        if [x["attributes"].get("sourceFileChecksum") for x in shots] == sums:
            print("ok", locale, "screenshots already there")
            continue
        for x in shots:
            must(call("DELETE", f"/v1/appScreenshots/{x['id']}"))
        if not s:
            s = must(call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": DISPLAY}, "relationships": {"appStoreVersionLocalization": {
                    "data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}))["data"]
        for f in files:
            upload(s["id"], f)
        print("replaced", locale, "from", lang)
    b = newest_build()
    if b:
        must(call("PATCH", f"/v1/appStoreVersions/{v['id']}/relationships/build", {"data": {"type": "builds", "id": b["id"]}}))
        print("attached build", b["attributes"]["version"])
    else:
        print("no processed build yet, run release-prepare again later")
    time.sleep(30)
    report()


def headers():
    v = target() or sys.exit("version not found, run release-prepare first")
    images = {}
    for loc in localizations(v["id"]):
        locale = loc["attributes"]["locale"]
        lang = lang_for(locale)
        data = open(os.path.join(SHOTS, "header", f"{lang}.png"), "rb").read()
        name = f"header-{lang}-{hashlib.md5(data).hexdigest()[:8]}.png"
        res = must(call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/placements"
                               "?filter[placementType]=PRODUCT_PAGE_HEADER_ASSET&include=image&limit=20"))
        names = [i["attributes"].get("fileName") for i in res.get("included", [])]
        if names == [name]:
            print("ok", locale, "header already there")
            continue
        if lang not in images:
            image = must(call("POST", "/v1/appAssetLibraryImages", {"data": {"type": "appAssetLibraryImages",
                "attributes": {"fileName": name, "fileSize": len(data), "category": "CREATIVE_ASSETS"},
                "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": APP}}}}}))["data"]
            for op in image["attributes"]["uploadOperations"]:
                must(call(op["method"], None, raw=data[op["offset"]:op["offset"] + op["length"]], url=op["url"],
                          headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])}))
            must(call("PATCH", f"/v1/appAssetLibraryImages/{image['id']}", {"data": {"type": "appAssetLibraryImages",
                "id": image["id"], "attributes": {"uploaded": True}}}))
            for _ in range(30):
                state = get(f"/v1/appAssetLibraryImages/{image['id']}")["attributes"].get("state")
                if state not in ("AWAITING_UPLOAD", "UPLOAD_COMPLETE"):
                    break
                time.sleep(5)
            print("uploaded", name, state)
            if state == "FAILED":
                sys.exit(1)
            images[lang] = image["id"]
        # A page has one header, so the old one goes first.
        for old in res["data"]:
            must(call("DELETE", f"/v1/appAssetLibraryPlacements/{old['id']}"))
        must(call("POST", "/v1/appAssetLibraryPlacements", {"data": {"type": "appAssetLibraryPlacements",
            "attributes": {"placementType": "PRODUCT_PAGE_HEADER_ASSET"}, "relationships": {
                "image": {"data": {"type": "appAssetLibraryImages", "id": images[lang]}},
                "appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}))
        print("replaced header", locale, names, "->", name)


def submit():
    v = target() or sys.exit("version not found, run release-prepare first")
    if not call("GET", f"/v1/appStoreVersions/{v['id']}/build").get("data"):
        sys.exit("no build attached")
    for e in tests():
        # A running test already has its planned end date.
        end = e["attributes"].get("endDate")
        if e["attributes"].get("startDate") and (not end or datetime.fromisoformat(end) > datetime.now(timezone.utc)):
            res = must(call("PATCH", f"/v2/appStoreVersionExperiments/{e['id']}", {"data": {
                "type": "appStoreVersionExperiments", "id": e["id"], "attributes": {"started": False}}}))
            print("stopped test", res["data"]["attributes"])
    subs = get(f"/v1/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&limit=20")
    sub = next((r for r in subs if r["attributes"]["state"] == "READY_FOR_REVIEW"), None) or must(call(
        "POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                                                   "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}}))["data"]
    must(call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
        "appStoreVersion": {"data": {"type": "appStoreVersions", "id": v["id"]}}}}}))
    res = must(call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions",
        "id": sub["id"], "attributes": {"submitted": True}}}))
    print("submitted", sub["id"], res["data"]["attributes"])


if __name__ == "__main__":
    {"release-report": report, "release-prepare": prepare, "release-headers": headers,
     "release-submit": submit}[sys.argv[1]]()
