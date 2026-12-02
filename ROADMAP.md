# Roadmapa — Hlídač záruk (Warranty Guard)

## Hned po schválení v1.0 (App Store Connect)
- [ ] Nahrát `AppStore/site/shots/iap-promo.png` (1024×1024) k IAP *Odemknout navždy* (`cz.zaruky.app.lifetime`) a zapnout **App Store Promotion**.
- [ ] Nahrát lokalizované bannery `AppStore/site/shots/header/*.png` (3840×1646) do **Media Manager → Header & Search Results**.
- [ ] Volitelně po prvních datech: **Product Page Optimization (PPO)** (A/B test ikony nebo 1. screenshotu) a **App Store Marketing Tools** (oficiální odznak + QR kód na web).

## v1.1 — Kvalita, ASO a drobná vylepšení
- [ ] **Nativní hodnocení v aplikaci**: už je v `main` (`017c807`, `PurchaseListView.offerReview()` po 3. uložené účtence) — dostane se k uživatelům v buildu v1.1.
- [ ] **Český podtitul**: `Skener účtenek a připomínky` (už uloženo v ASC, projeví se s další verzí).
- [ ] **Foundation Models prompt (`ReceiptParser.swift`)**: přepsat `@Guide` popisky a instrukce do angličtiny (nebo lokalizovat), aby on-device model stejně přesně četl EN/DE/ES/FR/IT/PL/PT/NL účtenky jako CZ/SK.
- [ ] **Limit 64 lokálních notifikací (`NotificationService.swift`)**: v `sync(with:)` seřadit aktivní nákupy podle nejbližšího `warrantyEndDate` a naplánovat prvních 64 (pro power-usery s 70+ účtenkami).
- [ ] **Featuring Nomination** (*App Enhancements*) v App Store Connect s dostatečným předstihem (~3 týdny před vydáním v1.1).

## Budoucí milník — Přeposílání e-mailových faktur přes Cloudflare
- **Cíl**: Uživatel přepošle online fakturu / účtenku z e-mailu na vlastní unikátní adresu (např. `<token>@<doména>`) přes **Cloudflare Email Routing + Email Worker**, odkud se PDF / příloha bezpečně doručí přímo do aplikace.
- **Na co pamatovat při návrhu**:
  - **Soukromí**: Udržet co nejpřísnější přístup (opt-in funkce, jen dočasné uložení / zašifrování přílohy do stažení aplikací a okamžité smazání z Cloudflare).
  - **App Privacy v ASC**: Ověřit, zda bude potřeba aktualizovat *App Privacy* štítek (aktuálně *Data Not Collected*), pokud data krátce projdou přes Cloudflare Worker.
