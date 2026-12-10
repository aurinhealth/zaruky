# Claude + Gemini ve vývoji Hlídače záruk

Claude dělá práci (kód, PR, App Store, TikTok). Gemini je druhý, nezávislý pár očí: nezná řešení,
takže najde i to, co autor nečekal. Claude Gemini ovládá sám v Petrově Chromu,
Petr nic nekopíruje. Nic navíc se neplatí (vše v Petrově Google AI Pro).

## 1. Každý PR: revize Gemini v Petrově Chromu

- Bezplatnou GitHub aplikaci Gemini Code Assist Google 17. 7. 2026 vypnul; zbyla jen verze pro
  Google Cloud s platebním účtem. Petr 10. 12. 2026 zvolil revizi přes Gemini v Chromu (zdarma).
- Claude dá Gemini (Deeper analysis – 4 Neon) diff PR a pravidla z `.gemini/styleguide.md`
  (jen chyby, které uživatel uvidí nebo které uloží špatná data). Gemini vrátí nálezy podle
  závažnosti (Critical, High, Medium) se scénářem.
- **PR se nesloučí, dokud každý nález Critical nebo High není opravený, nebo dokud nezávislá kontrola
  (Sonnet) nepotvrdí, že to chyba není.** Výsledek je v popisu PR v sekci „Code review“.
- Když Petrův PC nejede, revize počká a Claude to napíše do PR.

## 2. Nová funkce nebo oprava: Gemini napíše testy dřív, než je kód hotový

- Claude otevře Gemini v Petrově Chromu (model *Deeper analysis – 4 Neon*) a dá mu jen zadání
  (chování, ne kód). Gemini napíše okrajové scénáře.
- Claude z nich udělá XCTesty v `ZarukyTests/` v tom PR. Spouští je workflow **Build** na Macu v CI.
- Scénář, který na stávajícím kódu selže, ověří Sonnet: skutečná chyba se opraví ve stejném PR,
  sporný případ se v PR označí „Neshoda“ s oběma názory.
- Nejvíc se to vyplatí u `ReceiptParser` (čtení účtenek v 10 jazycích), výpočtu konce záruky
  a připomínek.
- Ukázka (10. 12. 2026): Gemini dostal jen popis `ReceiptParser.parseWithRules` a napsal 25 scénářů.
  Z nich je `ZarukyTests/ReceiptParserTests.swift`. Skutečné chyby, které odhalily (a jsou opravené):
  „Subtotal“ nebo „Celkem bez DPH“ místo ceny k úhradě, „suma“ uvnitř italského „Consuma“,
  „per lei“ a „6 ft“ jako měna RON a HUF, neexistující datum 31.02. přeskočené na 3. 3.,
  polské „mies.“ a portugalská „Garantia estendida + 2 anos“. Při kontrole Claude navíc našel,
  že cena bez oddělovače tisíců se usekla („12490“ → 90, „1299.00“ → 9) a „1.299,99“ → 9,99. Nezávislá kontrola Sonnetem pak našla, že „EUR“ se počítalo dvakrát
  a že polská „SUMA PTU“ nebo „Total TVA“ (řádek s daní) mohl vyhrát nad cenou; i to je opravené a v testech.

## 3. Každý TestFlight build: seznam okrajových případů a test na telefonu

- Gemini dostane seznam PR v buildu a napíše 5 až 10 okrajových případů (nový uživatel bez nákupu,
  6. účtenka, obnova nákupu, iPhone bez Apple Intelligence, americký formát data, účtenka v cizí měně,
  vypnuté notifikace, více zařízení přes iCloud).
- Claude je projde na Petrově iPhonu přes Tapwright. Petrovi do „Co testovat“ dá jen to, co sám
  ověřit neumí (skutečná papírová účtenka, Rodinné sdílení, druhé zařízení).

## 4. Kdo z rodiny Google co dělá

| Nástroj | K čemu | Kdy ne |
|---|---|---|
| **Gemini Code Assist** (GitHub) | nepoužíváme: bezplatná verze skončila 7/2026, placená chce Google Cloud | – |
| **Gemini aplikace, 4 Neon** | revize PR (bod 1), testy naslepo (bod 2), okrajové případy buildu (bod 3); kontrola snímků z workflow Screenshots proti textům v App Storu; **kontrola překladů** do 7 jazyků z `Translations/` rodilým okem (Claude dá anglický originál a kontext obrazovky) | 4 Carbon chce Ultra, nepotřebujeme |
| **Nano Banana** | **testovací účtenky**: fotky papírových účtenek se známými údaji (obchod, datum, cena, měna, záruka, S/N) z různých zemí, zmačkané, vybledlé termopapíry, šero, šikmo. Další krok: sada v `ZarukyTests/Fixtures/receipts/` + `expected.json` → měříme, kolik polí appka přečte správně, a hlídáme to při změně promptu nebo pravidel. Dál obrázky na TikTok a mockupy do App Storu (místo Figmy). | – |
| **Veo** (Flow) | jen marketing: krátká videa na TikTok a App Preview. Ve vývoji ne. | test appky |
| **Antigravity** (IDE) | jen když Petr programuje sám. Claude ho neovládá, body 1–3 jdou bez něj. Na Windows stejně nespustí iOS simulátor. | – |
| **Jules** | nepoužíváme: běží na Linuxu, iOS testy nespustí | – |

## Jak se ověřují nálezy Gemini

- Každý nález Gemini ověří Sonnet v kódu, bez znalosti závěru Gemini. Neověřené nálezy se neopravují
  a Petrovi se neposílají.
- Při neshodě Gemini a Sonnetu je bod v PR označený „Neshoda“ s oběma názory.
- Výsledek revize Gemini je v popisu PR v sekci „Code review“.

## Omezení

- Všechno potřebuje zapnutý Petrův PC s Chromem. Když je vypnutý, práce počká a Claude to v PR napíše.
- Gemini v Chromu občas odpoví „encountered an error“: Claude pošle jeden prompt po druhém, ne paralelně.
- Nic veřejného (příspěvek, cena, App Store) se neodešle bez Petrova OK.
