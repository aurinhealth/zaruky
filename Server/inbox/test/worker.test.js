import { test } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";
import { inboxId } from "../src/mail.js";

/** Just enough of an R2 bucket for the Worker. */
function fakeBucket() {
  const store = new Map();
  return {
    store,
    async head(key) { return store.has(key) ? { key } : null; },
    async get(key) {
      const o = store.get(key);
      return o ? { body: o.value, httpMetadata: o.options?.httpMetadata } : null;
    },
    async put(key, value, options) { store.set(key, { value, options }); },
    async delete(keys) { for (const k of [].concat(keys)) store.delete(k); },
    async list({ prefix }) {
      const objects = [...store.entries()].filter(([k]) => k.startsWith(prefix)).map(([key, o]) => ({
        key, size: o.value?.byteLength ?? 0, customMetadata: o.options?.customMetadata, uploaded: new Date(),
      }));
      return { objects, truncated: false };
    },
  };
}

const SECRET = "test-secret-0123456789-0123456789-abc";
const env = () => ({ MAIL_DOMAIN: "warrantyguard.com", INBOX: fakeBucket() });
const call = (e, method, path) =>
  worker.fetch(new Request(`https://x${path}`, { method, headers: { Authorization: `Bearer ${SECRET}` } }), e);

function mail(to, raw) {
  const bytes = new TextEncoder().encode(raw);
  let rejected = null;
  return {
    to, rawSize: bytes.byteLength,
    raw: new Blob([bytes]).stream(),
    setReject(reason) { rejected = reason; },
    get rejected() { return rejected; },
  };
}

const PDF_MAIL = (to) => `From: Alza <faktury@alza.cz>\r
To: ${to}\r
Subject: Fwd: Faktura k objednávce 123\r
MIME-Version: 1.0\r
Content-Type: multipart/mixed; boundary="b"\r
\r
--b\r
Content-Type: text/plain; charset=utf-8\r
\r
Dobrý den, v příloze faktura.\r
--b\r
Content-Type: application/pdf; name="Faktura.pdf"\r
Content-Disposition: attachment; filename="Faktura.pdf"\r
Content-Transfer-Encoding: base64\r
\r
JVBERi0xLjQKJSBmYWtlCg==\r
--b--\r
`;

test("registers, receives a PDF, lists, downloads and deletes it", async () => {
  const e = env();
  const reg = await (await call(e, "POST", "/v1/inbox")).json();
  const id = await inboxId(SECRET);
  assert.equal(reg.address, `${id}@warrantyguard.com`);

  const m = mail(reg.address, PDF_MAIL(reg.address));
  await worker.email(m, e);
  assert.equal(m.rejected, null);

  const list = await (await call(e, "GET", "/v1/items")).json();
  assert.equal(list.items.length, 1);
  assert.equal(list.items[0].type, "pdf");
  assert.equal(list.items[0].subject, "Fwd: Faktura k objednávce 123");
  assert.equal(list.items[0].from, "faktury@alza.cz");

  const file = await call(e, "GET", `/v1/items/${list.items[0].id}`);
  assert.equal(file.headers.get("Content-Type"), "application/pdf");
  assert.match(new TextDecoder().decode(await file.arrayBuffer()), /^%PDF/);

  assert.equal((await call(e, "DELETE", `/v1/items/${list.items[0].id}`)).status, 204);
  assert.equal((await call(e, "DELETE", `/v1/items/${list.items[0].id}`)).status, 404);
});

test("keeps the HTML body when there is no attachment", async () => {
  const e = env();
  const { address } = await (await call(e, "POST", "/v1/inbox")).json();
  const raw = `From: shop@example.com\r\nTo: ${address}\r\nSubject: Order\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Total 1 299 Kč</p>\r\n`;
  await worker.email(mail(address, raw), e);
  const { items } = await (await call(e, "GET", "/v1/items")).json();
  assert.equal(items[0].type, "html");
});

test("rejects unknown addresses and wrong secrets", async () => {
  const e = env();
  const m = mail("k7m2x9qp4h@warrantyguard.com", PDF_MAIL("k7m2x9qp4h@warrantyguard.com"));
  await worker.email(m, e);
  assert.match(m.rejected, /Unknown address/);
  const res = await worker.fetch(new Request("https://x/v1/items", { headers: { Authorization: "Bearer short" } }), e);
  assert.equal(res.status, 401);
});

test("deleting the inbox removes waiting receipts and the address", async () => {
  const e = env();
  const { address } = await (await call(e, "POST", "/v1/inbox")).json();
  await worker.email(mail(address, PDF_MAIL(address)), e);
  assert.equal((await call(e, "DELETE", "/v1/inbox")).status, 204);
  assert.equal(e.INBOX.store.size, 0);
});
