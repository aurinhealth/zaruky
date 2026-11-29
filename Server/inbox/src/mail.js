// Pure helpers, shared by the Worker and the tests.

// 32 letters and digits without look-alikes (no l, o, 0, 1), 5 bits each.
export const ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789";
export const ID_LENGTH = 10;

/** The inbox id for a device secret: the first 50 bits of SHA-256(secret). The app computes the same. */
export async function inboxId(secret) {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret)));
  let bits = 0, value = 0, out = "";
  for (const byte of digest) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5 && out.length < ID_LENGTH) {
      out += ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
    if (out.length === ID_LENGTH) break;
    value &= (1 << bits) - 1;
  }
  return out;
}

/** "K7m2x9qp4h+amazon@domain" → "k7m2x9qp4h"; null when it isn't one of ours. */
export function idFromAddress(address, domain) {
  const match = /^([^@+]+)(?:\+[^@]*)?@(.+)$/.exec(String(address).trim().toLowerCase());
  if (!match || match[2] !== domain.toLowerCase()) return null;
  return isValidId(match[1]) ? match[1] : null;
}

export function isValidId(id) {
  return typeof id === "string" && id.length === ID_LENGTH && [...id].every((c) => ALPHABET.includes(c));
}

const TYPES = {
  "application/pdf": "pdf",
  "image/jpeg": "jpg",
  "image/jpg": "jpg",
  "image/png": "png",
  "image/heic": "heic",
  "image/heif": "heic",
  "image/webp": "webp",
};

function kind(attachment) {
  const mime = String(attachment.mimeType || "").toLowerCase();
  if (TYPES[mime]) return TYPES[mime];
  const ext = String(attachment.filename || "").toLowerCase().split(".").pop();
  if (ext === "pdf") return "pdf";
  if (["jpg", "jpeg", "png", "heic", "webp"].includes(ext)) return ext === "jpeg" ? "jpg" : ext;
  return null;
}

function byteLength(content) {
  if (content == null) return 0;
  if (typeof content === "string") return content.length;
  return content.byteLength ?? content.length ?? 0;
}

// Words that name an invoice or receipt in the app's languages, or the terms and
// conditions that shops attach next to it.
const RECEIPT_WORDS = /fakt|invoice|rechnung|receipt|beleg|quittung|u[cč]tenk|doklad|bloc|paragon|faktura|factura|fattura|facture|re[cç]u|recibo|ricevuta|bon|kassa|nota|order|objedn|bestell|pedido|commande|ordine/;
const NOT_RECEIPT_WORDS = /podm[ií]nk|terms|agb|condition|widerruf|odstoupen|reklama[cč]n[ií] [rř][aá]d|newsletter|leaflet|katalog|catalog/;

/**
 * Picks the one file of a forwarded e-mail that is the receipt: a PDF that reads like an
 * invoice first, then any PDF that isn't the shop's terms, then the largest picture.
 * Small pictures (logos, signatures, tracking pixels) are skipped.
 */
export function pickAttachment(attachments) {
  const files = (attachments || [])
    .map((a) => ({ a, type: kind(a), size: byteLength(a.content), name: String(a.filename || "").toLowerCase() }))
    .filter((f) => f.type && f.size > 0);
  const pdfs = files.filter((f) => f.type === "pdf" && !NOT_RECEIPT_WORDS.test(f.name));
  const named = pdfs.find((f) => RECEIPT_WORDS.test(f.name));
  if (named) return named;
  if (pdfs.length) return pdfs[0];
  const pictures = files
    .filter((f) => f.type !== "pdf" && f.size >= 20 * 1024 && f.a.disposition !== "inline")
    .sort((x, y) => y.size - x.size);
  if (pictures.length) return pictures[0];
  // Inline pictures last: a phone photo pasted into the mail body.
  const inline = files.filter((f) => f.type !== "pdf" && f.size >= 60 * 1024).sort((x, y) => y.size - x.size);
  return inline[0] ?? null;
}

export const CONTENT_TYPES = {
  pdf: "application/pdf",
  jpg: "image/jpeg",
  png: "image/png",
  heic: "image/heic",
  webp: "image/webp",
  html: "text/html; charset=utf-8",
};

/** Turns a plain-text mail body into a small HTML page the app can print to PDF. */
export function textToHtml(text) {
  const escaped = String(text)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
  return `<!doctype html><meta charset="utf-8"><pre style="font: 14px -apple-system, sans-serif; white-space: pre-wrap">${escaped}</pre>`;
}

/** Header values go into R2 metadata, which must stay small and single-line. */
export function clip(value, max = 200) {
  return String(value ?? "").replace(/[\r\n\t]+/g, " ").trim().slice(0, max);
}
