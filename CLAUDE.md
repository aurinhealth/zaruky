# Hlídač záruk / Warranty Guard (iOS)

Přehled appky, jazyků a buildů: `README.md`. Plán: `ROADMAP.md`.

## Pravidla

- Appka nemá s žádnou jinou firmou nic společného: žádný cizí branding, odkaz ani zmínka v appce, v App Storu ani na webu.
- Data uživatele neopouští telefon (App Store: *Data Not Collected*), jen iCloud (CloudKit, privátní databáze).
- Nový nebo změněný anglický text v `L(…)` doplň i do `Zaruky/Models/Translations/` (sk, pl, fr, es, it, pt, nl).
- SwiftData + CloudKit: nové vlastnosti s výchozí hodnotou nebo volitelné, nic nepřejmenovávat ani nemazat.
- Nic veřejného (App Store, ceny, příspěvky) bez Petrova OK.

## Spolupráce s Gemini (podrobně `docs/ai-team.md`)

1. **Každý PR** reviduje Gemini v Petrově Chromu: dej mu diff a pravidla z `.gemini/styleguide.md`
   (GitHub aplikace Gemini Code Assist zdarma už není). Nález Critical nebo High: oprav ho, nebo ať
   Sonnet nezávisle potvrdí, že to chyba není, a odpověz pod komentář s důvodem. Do té doby PR neslučuj.
   Revizi Gemini shrň v popisu PR v sekci „Code review“; neshodu Gemini a Sonnetu označ „Neshoda“.
2. **Nová funkce nebo oprava logiky** (parser účtenek, data záruk, připomínky, paywall): nejdřív dej
   Gemini v Petrově Chromu (Deeper analysis – 4 Neon) jen zadání, ne kód, ať napíše okrajové scénáře.
   Z nich udělej XCTesty v `ZarukyTests/`. Selhaný test ověř Sonnetem, pak oprav kód.
3. **TestFlight build**: Gemini napíše 5–10 okrajových případů ze seznamu PR, projdi je přes Tapwright.
4. Každý nález Gemini ověř Sonnetem v kódu, než ho opravíš nebo pošleš Petrovi.
5. Když Petrův PC nejede, revize a testy od Gemini počkají; napiš to do PR.

## Testy

- `ZarukyTests` (XCTest, hostované v appce) běží ve workflow **Build** na každém PR.
- `ReceiptParser.parseWithRules` je čistá funkce, testuj ji přímo textem účtenky.
