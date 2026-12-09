#!/usr/bin/env python3
"""Checks and fixes the App Store metadata of version 1.0 through the App Store Connect API.

  asc_review.py report         lists screenshots, texts that mention a price, and review state
  asc_review.py delete         deletes the paywall screenshot (file name contains "paywall") in every language
  asc_review.py submit         resubmits the open review submission
  asc_review.py marketing-url  sets marketingUrl to https://warrantyguard.pages.dev in every localization
  asc_review.py iap-pricing    read only: lifetime IAP state, its price schedule, lowest price points, offer codes
  asc_review.py promo-plan     read only: prints the price schedule that sells the lifetime unlock for PROMO_PRICE
                               (CZK, default 0) from PROMO_START (YYYY-MM-DD) for PROMO_DAYS days, then 129 Kč again
  asc_review.py promo-apply    sends that schedule to App Store Connect (only with Petr's OK on the date)
  asc_review.py promo-cancel   puts back the plain schedule: 129 Kč in CZE, other countries equalized

Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, like asc_capability.py.
"""
import json, re, sys, urllib.error, urllib.request
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import asc_capability as asc

APP = "6839827530"
VERSION = "df31e98e-cacb-4b22-a18a-420ce603e94f"
APP_INFO = "74577561-a783-46c7-908e-e76e0b96c159"
PRICE = re.compile(r"\d+\s*(Kč|Kc|€|EUR|zł|\$)|\b(129|99)\b|zdarma|grati|free\b|kostenlos|darmo|gratuit|zadarmo|"
                   r"sleva|zľava|rabatt|discount|rebaja|sconto|desconto|korting|promo|cena\b|price|preis|prix|precio|prezzo|preço|prijs",
                   re.I)


def call(method, path, body=None):
    base = "https://api.appstoreconnect.apple.com"
    req = urllib.request.Request(base + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + asc.token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as res:
            return json.load(res) if res.status != 204 else {}
    except urllib.error.HTTPError as err:
        text = err.read().decode()[:1500]
        print(f"!! {method} {path} -> {err.code}: {text}")
        return {"error": err.code, "text": text}


def screenshots():
    for loc in call("GET", f"/v1/appStoreVersions/{VERSION}/appStoreVersionLocalizations?limit=50")["data"]:
        for s in call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets?limit=50")["data"]:
            shots = call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots?limit=50")["data"]
            yield loc, s, shots


def report():
    v = call("GET", f"/v1/appStoreVersions/{VERSION}")["data"]["attributes"]
    print("version", v["versionString"], v.get("appStoreState"), v.get("appVersionState"))
    for loc, s, shots in screenshots():
        names = [x["attributes"]["fileName"] for x in shots]
        print(loc["attributes"]["locale"], s["attributes"]["screenshotDisplayType"], len(names), names)
    print("--- texts that may mention a price")
    for loc in call("GET", f"/v1/appStoreVersions/{VERSION}/appStoreVersionLocalizations?limit=50")["data"]:
        for field in ("promotionalText", "keywords", "whatsNew", "description"):
            text = loc["attributes"].get(field) or ""
            for m in PRICE.finditer(text):
                a, b = max(0, m.start() - 50), m.end() + 50
                print(f"{loc['attributes']['locale']} {field}: ...{text[a:b]!r}...")
    for loc in call("GET", f"/v1/appInfos/{APP_INFO}/appInfoLocalizations?limit=50")["data"]:
        at = loc["attributes"]
        print(at["locale"], "name:", at.get("name"), "| subtitle:", at.get("subtitle"))
    print("--- review submissions")
    for r in call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&limit=20")["data"]:
        print(r["id"], r["attributes"])


def delete():
    n = 0
    for loc, s, shots in screenshots():
        for x in shots:
            if "paywall" in (x["attributes"]["fileName"] or "").lower():
                res = call("DELETE", f"/v1/appScreenshots/{x['id']}")
                print("deleted" if "error" not in res else "FAILED", loc["attributes"]["locale"], x["attributes"]["fileName"])
                n += 1
    print("paywall screenshots found:", n)


def submit():
    subs = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&limit=20")["data"]
    open_ = [r for r in subs if r["attributes"]["state"] in ("UNRESOLVED_ISSUES", "READY_FOR_REVIEW")]
    if not open_:
        sys.exit("no open review submission: " + str([r["attributes"] for r in subs]))
    sid = open_[0]["id"]
    items = call("GET", f"/v1/reviewSubmissions/{sid}/items?include=appStoreVersion")
    for it in items["data"]:
        rel = (it.get("relationships", {}).get("appStoreVersion", {}).get("data") or {})
        print("item", it["id"], it["attributes"], "version:", rel.get("id"))
        # A rejected item must be marked resolved (what "Update Review" does in the web UI)
        # before the submission can be sent again.
        if it["attributes"]["state"] in ("REJECTED", "UNRESOLVED"):
            res = call("PATCH", f"/v1/reviewSubmissionItems/{it['id']}",
                       {"data": {"type": "reviewSubmissionItems", "id": it["id"], "attributes": {"resolved": True}}})
            print("  resolved ->", res.get("data", {}).get("attributes", res))
    res = call("PATCH", f"/v1/reviewSubmissions/{sid}",
               {"data": {"type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
    if "error" in res:
        sys.exit(1)
    print("submitted", sid, res["data"]["attributes"])


def marketing_url():
    url = "https://warrantyguard.pages.dev"
    locs = call("GET", f"/v1/appStoreVersions/{VERSION}/appStoreVersionLocalizations?limit=50")["data"]
    updated = 0
    for loc in locs:
        locale = loc["attributes"]["locale"]
        if loc["attributes"].get("marketingUrl") == url:
            print("ok     ", locale, "(already set)")
            continue
        res = call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                   {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"],
                             "attributes": {"marketingUrl": url}}})
        if "error" in res:
            print("FAILED ", locale)
        else:
            print("updated", locale, "->", url)
            updated += 1
    print("localizations updated:", updated)


IAP = "6840056288"


def iap_pricing():
    """Read only. Shows what a one-day promo of the lifetime unlock can use."""
    v = call("GET", f"/v1/appStoreVersions/{VERSION}")["data"]["attributes"]
    print("version", v["versionString"], v.get("appStoreState"))
    iap = call("GET", f"/v2/inAppPurchases/{IAP}")
    print("iap", json.dumps(iap.get("data", {}).get("attributes", iap))[:600])
    sched = call("GET", f"/v2/inAppPurchases/{IAP}/iapPriceSchedule?include=baseTerritory,manualPrices,automaticPrices")
    print("schedule", json.dumps(sched.get("data", sched))[:400])
    for inc in sched.get("included", [])[:20]:
        print("  ", inc["type"], inc["id"][:60], json.dumps(inc.get("attributes", {}))[:200],
              json.dumps(inc.get("relationships", {}).get("territory", {}).get("data")))
    for terr in ("USA", "DEU", "GBR", "POL"):
        res = call("GET", f"/v1/inAppPurchasePriceSchedules/{IAP}/automaticPrices?filter[territory]={terr}"
                          "&include=inAppPurchasePricePoint&limit=10")
        pts = {i["id"]: i["attributes"].get("customerPrice") for i in res.get("included", [])}
        for pr in res.get("data", []):
            pp = pr["relationships"]["inAppPurchasePricePoint"]["data"]["id"]
            print(terr, pts.get(pp), "from", pr["attributes"].get("startDate"), "to", pr["attributes"].get("endDate"))
    for terr in ("CZE", "USA", "DEU"):
        pts = call("GET", f"/v2/inAppPurchases/{IAP}/pricePoints?filter[territory]={terr}&limit=8")
        print(terr, "lowest price points:",
              [(p["attributes"].get("customerPrice"), p["attributes"].get("proceeds")) for p in pts.get("data", [])])
    for path in (f"/v2/inAppPurchases/{IAP}/offerCodes", f"/v2/inAppPurchases/{IAP}/promotedPurchase"):
        res = call("GET", path)
        print(path, json.dumps(res.get("data", res))[:600])


BASE_PRICE = "129.0"   # CZK, the normal price of the lifetime unlock


def cze_point(customer_price):
    url = f"/v2/inAppPurchases/{IAP}/pricePoints?filter[territory]=CZE&limit=200"
    while url:
        res = call("GET", url)
        for p in res.get("data", []):
            if p["attributes"]["customerPrice"] == customer_price:
                return p["id"]
        nxt = res.get("links", {}).get("next")
        url = nxt.replace("https://api.appstoreconnect.apple.com", "") if nxt else None
    sys.exit(f"no CZE price point {customer_price}")


def schedule_body(periods):
    """periods: list of (customer price in CZK, startDate or None, endDate or None)."""
    refs, included = [], []
    for i, (price, start, end) in enumerate(periods):
        ref = "${price%d}" % i
        refs.append({"type": "inAppPurchasePrices", "id": ref})
        included.append({"type": "inAppPurchasePrices", "id": ref,
                         "attributes": {"startDate": start, "endDate": end},
                         "relationships": {"inAppPurchasePricePoint": {"data": {
                             "type": "inAppPurchasePricePoints", "id": cze_point(price)}}}})
    return {"data": {"type": "inAppPurchasePriceSchedules", "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": IAP}},
                "baseTerritory": {"data": {"type": "territories", "id": "CZE"}},
                "manualPrices": {"data": refs}}},
            "included": included}


def promo_periods():
    import datetime, os
    start = datetime.date.fromisoformat(os.environ["PROMO_START"])
    days = int(os.environ.get("PROMO_DAYS") or 2)
    end = start + datetime.timedelta(days=days)
    if start <= datetime.date.today():
        sys.exit("PROMO_START must be in the future")
    # Apple switches prices at local midnight per country. Other countries follow CZE by equalization.
    promo_price = os.environ.get("PROMO_PRICE") or "0.0"   # CZK customer price, e.g. "32.0" for 75 % off
    return [(BASE_PRICE, None, start.isoformat()), (promo_price, start.isoformat(), end.isoformat()),
            (BASE_PRICE, end.isoformat(), None)]


def promo(apply):
    periods = promo_periods()
    for price, start, end in periods:
        print(f"CZE {price} CZK  from {start or 'now'}  to {end or 'open end'}")
    body = schedule_body(periods)
    print(json.dumps(body, indent=1))
    if not apply:
        print("dry run, nothing sent")
        return
    res = call("POST", "/v1/inAppPurchasePriceSchedules", body)
    if "error" in res:
        sys.exit(1)
    print("price schedule saved")
    iap_pricing()


def promo_cancel():
    res = call("POST", "/v1/inAppPurchasePriceSchedules", schedule_body([(BASE_PRICE, None, None)]))
    if "error" in res:
        sys.exit(1)
    print("price schedule reset to 129 CZK")
    iap_pricing()


if __name__ == "__main__":
    {"report": report, "delete": delete, "submit": submit, "marketing-url": marketing_url,
     "iap-pricing": iap_pricing, "promo-plan": lambda: promo(False), "promo-apply": lambda: promo(True),
     "promo-cancel": promo_cancel}[sys.argv[1]]()
