import PostalMime from "postal-mime";
import { CONTENT_TYPES, clip, idFromAddress, inboxId, pickAttachment, textToHtml } from "./mail.js";

// Limits that keep spam and mistakes from piling up. R2 also deletes anything under mail/
// that is older than 30 days (lifecycle rule, see README).
const MAX_MESSAGE_BYTES = 20 * 1024 * 1024;
const MAX_PENDING = 50;
const MAX_HTML_BYTES = 2 * 1024 * 1024;

export default {
  /** Email Routing hands every message sent to the domain to this handler. */
  async email(message, env) {
    const id = idFromAddress(message.to, env.MAIL_DOMAIN);
    if (!id || !(await env.INBOX.head(`inboxes/${id}`))) {
      message.setReject("Unknown address. Check the address in the Warranty Guard app.");
      return;
    }
    if (message.rawSize > MAX_MESSAGE_BYTES) {
      message.setReject("The e-mail is too large. Warranty Guard accepts receipts up to 20 MB.");
      return;
    }
    const pending = await env.INBOX.list({ prefix: `mail/${id}/`, limit: MAX_PENDING });
    if (pending.objects.length >= MAX_PENDING) {
      message.setReject("This inbox is full. Open Warranty Guard to bring the waiting receipts in.");
      return;
    }

    const raw = await new Response(message.raw).arrayBuffer();
    const email = await PostalMime.parse(raw);
    const item = await receiptFrom(email);
    if (!item) {
      message.setReject("No receipt found. Forward the e-mail with the receipt attached as a PDF or picture.");
      return;
    }

    const key = `mail/${id}/${Date.now().toString(36)}-${crypto.randomUUID().slice(0, 8)}.${item.type}`;
    await env.INBOX.put(key, item.content, {
      httpMetadata: { contentType: CONTENT_TYPES[item.type] },
      customMetadata: {
        subject: clip(item.subject ?? email.subject),
        from: clip(email.from?.address),
        filename: clip(item.filename, 120),
        received: new Date().toISOString(),
      },
    });
  },

  /** The app's API. Every call carries the device secret as a bearer token; the inbox id is derived from it. */
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "");
    if (path === "" || path === "/health") return json({ ok: true });

    const secret = (request.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
    if (secret.length < 32 || secret.length > 128) return json({ error: "unauthorized" }, 401);
    const id = await inboxId(secret);
    const address = `${id}@${env.MAIL_DOMAIN}`;

    if (path === "/v1/inbox") {
      if (request.method === "POST") {
        if (!(await env.INBOX.head(`inboxes/${id}`))) {
          await env.INBOX.put(`inboxes/${id}`, new Date().toISOString());
        }
        return json({ address });
      }
      if (request.method === "DELETE") {
        await deleteAll(env, id);
        return new Response(null, { status: 204 });
      }
    }

    if (path === "/v1/items" && request.method === "GET") {
      const list = await env.INBOX.list({ prefix: `mail/${id}/`, limit: MAX_PENDING, include: ["customMetadata"] });
      const items = list.objects.map((o) => ({
        id: o.key.slice(`mail/${id}/`.length),
        type: o.key.split(".").pop(),
        size: o.size,
        subject: o.customMetadata?.subject ?? "",
        from: o.customMetadata?.from ?? "",
        filename: o.customMetadata?.filename ?? "",
        received: o.customMetadata?.received ?? o.uploaded.toISOString(),
      }));
      return json({ address, items });
    }

    const match = /^\/v1\/items\/([a-z0-9-]+\.[a-z]+)$/.exec(path);
    if (match) {
      const key = `mail/${id}/${match[1]}`;
      if (request.method === "GET") {
        const object = await env.INBOX.get(key);
        if (!object) return json({ error: "not found" }, 404);
        return new Response(object.body, {
          headers: { "Content-Type": object.httpMetadata?.contentType ?? "application/octet-stream" },
        });
      }
      if (request.method === "DELETE") {
        // 404 tells a second device that another one already took this receipt.
        if (!(await env.INBOX.head(key))) return json({ error: "not found" }, 404);
        await env.INBOX.delete(key);
        return new Response(null, { status: 204 });
      }
    }
    return json({ error: "not found" }, 404);
  },
};

/** The receipt file of the e-mail, or its body when the shop put the receipt in the text. */
async function receiptFrom(email) {
  const picked = pickAttachment(email.attachments);
  if (picked) {
    return { type: picked.type, content: picked.a.content, filename: picked.a.filename };
  }
  // A forwarded e-mail can carry the original as an attached .eml.
  for (const attachment of email.attachments || []) {
    if (String(attachment.mimeType).toLowerCase() === "message/rfc822") {
      const inner = await PostalMime.parse(attachment.content);
      const found = await receiptFrom(inner);
      if (found) return { ...found, subject: found.subject ?? inner.subject };
    }
  }
  const html = email.html || (email.text ? textToHtml(email.text) : null);
  if (!html) return null;
  const content = new TextEncoder().encode(html);
  if (content.byteLength > MAX_HTML_BYTES) return null;
  return { type: "html", content, filename: "" };
}

async function deleteAll(env, id) {
  let cursor;
  do {
    const list = await env.INBOX.list({ prefix: `mail/${id}/`, cursor });
    if (list.objects.length) await env.INBOX.delete(list.objects.map((o) => o.key));
    cursor = list.truncated ? list.cursor : undefined;
  } while (cursor);
  await env.INBOX.delete(`inboxes/${id}`);
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
