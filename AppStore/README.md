# App Store podklady

`site/` je statický web podpory a zásad soukromí (Cloudflare Pages, výstupní složka `AppStore/site`, bez buildu). Oba HTML soubory (`index.html`, `privacy.html`) obsahují Apple Smart App Banner (`app-id=6839827530`).

## Grafické podklady
- `site/shots/<jazyk>/` — screenshoty do App Storu (1320 × 2868)
- `site/shots/header/<jazyk>.png` — Header & Search Results grafika (3840 × 1646, 10 jazyků) pro App Store Connect Media Manager / Featuring
- `site/shots/iap-promo.png` — Promotional Image (1024 × 1024 RGB PNG bez alfa kanálu) pro IAP *Odemknout navždy* (`cz.zaruky.app.lifetime`), jazykově neutrální pro všech 13 lokalizací
- `site/shots/iap-review.jpg` — snímek obrazovky pro kontrolu nákupu v aplikaci (App Review)

## Poznámky k App Review & CI
- **Guideline 2.3.7**: Screenshoty nesmí zmiňovat cenu aplikace, „zdarma“ ani slevy (zamítnuto 2. 12. 2026), proto v nich není obrazovka s nákupem. Pokud by reviewer namítal i ceny produktů na ukázkových účtenkách (screenshoty 1–3), spusť workflow `Screenshots` s volbou `no_prices: true` (`-demoNoPrices`), které vygeneruje čistou sadu bez cen.
- **Marketing URL**: Workflow `App Store Connect` s `mode: marketing-url` nastaví `https://warrantyguard.pages.dev` u všech lokalizací v1.0 přes ASC API.
