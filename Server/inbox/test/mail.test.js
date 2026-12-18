import { test } from "node:test";
import assert from "node:assert/strict";
import { ALPHABET, idFromAddress, inboxId, pickAttachment, textToHtml } from "../src/mail.js";

const bytes = (n) => new Uint8Array(n);

test("inbox id is stable, 10 characters from the alphabet", async () => {
  const id = await inboxId("a".repeat(43));
  assert.equal(id.length, 10);
  assert.ok([...id].every((c) => ALPHABET.includes(c)));
  assert.equal(id, await inboxId("a".repeat(43)));
  assert.notEqual(id, await inboxId("b".repeat(43)));
  // Same value the Swift side must produce (InboxServiceTests / README).
  assert.equal(await inboxId("test-secret-0123456789-0123456789-abc"), EXPECTED);
});

// The Swift side (InboxService.inboxID) must produce the same value.
const EXPECTED = "6scgu6tg93";

test("address parsing", () => {
  assert.equal(idFromAddress("K7m2x9qp4h@Warrantyguard.com", "warrantyguard.com"), "k7m2x9qp4h");
  assert.equal(idFromAddress("k7m2x9qp4h+alza@warrantyguard.com", "warrantyguard.com"), "k7m2x9qp4h");
  assert.equal(idFromAddress("k7m2x9qp4h@other.com", "warrantyguard.com"), null);
  assert.equal(idFromAddress("short@warrantyguard.com", "warrantyguard.com"), null);
  assert.equal(idFromAddress("k7m2x9qp41@warrantyguard.com", "warrantyguard.com"), null); // "1" isn't used
});

test("prefers the invoice PDF over the shop's terms", () => {
  const picked = pickAttachment([
    { filename: "obchodni-podminky.pdf", mimeType: "application/pdf", content: bytes(5000) },
    { filename: "logo.png", mimeType: "image/png", content: bytes(3000) },
    { filename: "Faktura_2026123.pdf", mimeType: "application/pdf", content: bytes(80000) },
  ]);
  assert.equal(picked.a.filename, "Faktura_2026123.pdf");
});

test("takes any PDF when none is named like an invoice", () => {
  const picked = pickAttachment([{ filename: "123456.pdf", mimeType: "application/octet-stream", content: bytes(9000) }]);
  assert.equal(picked.type, "pdf");
});

test("takes the largest real picture, skips logos and terms", () => {
  assert.equal(pickAttachment([{ filename: "AGB.pdf", mimeType: "application/pdf", content: bytes(9000) }]), null);
  const picked = pickAttachment([
    { filename: "logo.png", mimeType: "image/png", content: bytes(4000), disposition: "inline" },
    { filename: "IMG_1.jpeg", mimeType: "image/jpeg", content: bytes(900000) },
    { filename: "IMG_2.jpeg", mimeType: "image/jpeg", content: bytes(300000) },
  ]);
  assert.equal(picked.a.filename, "IMG_1.jpeg");
});

test("plain text body is escaped", () => {
  assert.match(textToHtml("Total <b>1 299 Kč</b> & more"), /&lt;b&gt;1 299 Kč&lt;\/b&gt; &amp; more/);
});
