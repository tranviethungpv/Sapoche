import { DurableObject } from "cloudflare:workers";
import { logEvent } from "./log";
import { servePair } from "./pair";
import { retireSync } from "./sync";

/**
 * Accounts (docs/plans/2026-12-01-google-account.md). A person proves who they are with a Google ID token, once, and gets a
 * session of Sapoche's own: a string signed with `ACCOUNT_SECRET`, good for months, because the ID token lives one hour and a
 * room's WebSocket reconnects all day. The session says only an opaque user id (an HMAC of Google's `sub`: the store holds no
 * name, no email and no `sub`) and the generation of the account (see `Account.bump`: a higher one makes the older sessions
 * worthless).
 *
 * The account also holds the library's sync key for the person, wrapped with a key derived from the same secret, so that
 * a new device that logs in gets the key without a recovery code. That is a choice with a price: whoever runs this Worker can
 * read the library of a person who lets the server keep the key. A person who does not want that does not log in, or deletes
 * the key here (`DELETE /account/key`) and goes on with the recovery code.
 *
 * Rooms only look at the session (`verifySession`) and keep nothing of it: a member there is still the hash of the device's id.
 */

/** `/account`, `/account/session`, `/account/key`, `/account/revoke`. */
export const ACCOUNT_ROUTE = /^\/account(?:\/(session|key|revoke|pair(?:\/[A-Za-z0-9]{8})?))?$/;

/** How long a session lives; a device renews it (`POST /account/session` with the session) while it is used. */
const SESSION_MS = 180 * 24 * 3600 * 1000;
/** The sign-in of Google lives an hour; a clock a minute off is let pass. */
const SKEW_S = 60;
const GOOGLE_JWKS = "https://www.googleapis.com/oauth2/v3/certs";
const ISSUERS = new Set(["https://accounts.google.com", "accounts.google.com"]);
/** How long the keys of Google are kept before they are asked for again. */
const JWKS_KEEP_MS = 3600 * 1000;
const MAX_BODY = 8192;
const KEY_CODE = /^[A-Z2-7]{52}$/;

const NO_STORE = { "Cache-Control": "no-store" };
type Bytes = Uint8Array<ArrayBuffer>;
const encoder = new TextEncoder();

function b64url(bytes: ArrayBuffer | Uint8Array): string {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let text = "";
  for (const b of view) text += String.fromCharCode(b);
  return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function fromB64url(text: string): Bytes | null {
  try {
    const padded = text.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (text.length % 4)) % 4);
    return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
}

function hex(bytes: ArrayBuffer | Uint8Array): string {
  return Array.from(bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes), (b) => b.toString(16).padStart(2, "0")).join("");
}

function sameBytes(a: Bytes, b: Bytes): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

const json = (body: unknown, status = 200) => Response.json(body, { status, headers: NO_STORE });
const refuse = (status: number, error: string) => json({ error }, status);

// ---------------------------------------------------------------------------------------------- keys of the Worker

async function hmac(secret: string, label: string, data: string): Promise<Bytes> {
  const key = await crypto.subtle.importKey("raw", await hkdf(secret, `sapoche-account/${label}`), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(data)));
}

/** One 32-byte key out of the secret per use, so that the key that signs is not the key that wraps. */
async function hkdf(secret: string, info: string): Promise<Bytes> {
  const base = await crypto.subtle.importKey("raw", encoder.encode(secret), "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt: new Uint8Array(0), info: encoder.encode(info) }, base, 256));
}

/** The user id: 32 hex digits that name the account and cannot be turned back into Google's `sub` without the secret. */
async function userId(secret: string, sub: string): Promise<string> {
  return hex((await hmac(secret, "user", sub)).slice(0, 16));
}

// -------------------------------------------------------------------------------------------------- Google's token

interface Jwk extends JsonWebKey {
  kid?: string;
}

let jwksCache: { at: number; keys: Jwk[]; from: string } | null = null;

async function googleKeys(env: Env, refresh: boolean): Promise<Jwk[]> {
  const from = env.GOOGLE_JWKS_URL || GOOGLE_JWKS;
  if (!refresh && jwksCache && jwksCache.from === from && Date.now() - jwksCache.at < JWKS_KEEP_MS) return jwksCache.keys;
  const response = await fetch(from);
  if (!response.ok) throw new Error(`jwks ${response.status}`);
  const body = (await response.json()) as { keys?: Jwk[] };
  jwksCache = { at: Date.now(), keys: body.keys ?? [], from };
  return jwksCache.keys;
}

/**
 * The `sub` of a Google ID token, or null. All of these have to hold: the signature is Google's (RS256, a key of its list), the
 * issuer is Google, the token is for one of the clients of Sapoche (`aud`: a token made for another app is not taken), and it has
 * not run out. Nothing else of the token is read: not the email, not the name.
 */
export async function verifyGoogleToken(env: Env, token: string): Promise<string | null> {
  const clients = (env.GOOGLE_CLIENT_IDS ?? "").split(",").map((c) => c.trim()).filter(Boolean);
  const parts = token.split(".");
  if (parts.length !== 3 || !clients.length) return null;
  const header = parseObject(fromB64url(parts[0]));
  const claims = parseObject(fromB64url(parts[1]));
  const signature = fromB64url(parts[2]);
  if (!header || !claims || !signature || header.alg !== "RS256" || typeof header.kid !== "string") return null;

  let keys: Jwk[];
  try {
    keys = await googleKeys(env, false);
    // A key Google has just started to use is not in the copy kept: ask once more before refusing
    if (!keys.some((k) => k.kid === header.kid)) keys = await googleKeys(env, true);
  } catch {
    return null;
  }
  const jwk = keys.find((k) => k.kid === header.kid);
  if (!jwk) return null;
  const key = await crypto.subtle.importKey("jwk", { ...jwk, alg: "RS256", ext: true }, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
  if (!(await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, signature, encoder.encode(`${parts[0]}.${parts[1]}`)))) return null;

  const now = Date.now() / 1000;
  if (typeof claims.iss !== "string" || !ISSUERS.has(claims.iss)) return null;
  if (typeof claims.aud !== "string" || !clients.includes(claims.aud)) return null;
  if (typeof claims.exp !== "number" || claims.exp + SKEW_S < now) return null;
  if (typeof claims.iat === "number" && claims.iat - SKEW_S > now) return null;
  return typeof claims.sub === "string" && claims.sub.length > 0 && claims.sub.length <= 64 ? claims.sub : null;
}

function parseObject(bytes: Bytes | null): Record<string, unknown> | null {
  if (!bytes) return null;
  try {
    const value = JSON.parse(new TextDecoder().decode(bytes));
    return typeof value === "object" && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

// ------------------------------------------------------------------------------------------------------- sessions

interface Claims {
  /** The user id. */
  u: string;
  /** The generation of the account the session was made in. */
  g: number;
  /** When it runs out (ms). */
  e: number;
}

async function makeSession(env: Env, claims: Claims): Promise<string> {
  const body = b64url(encoder.encode(JSON.stringify(claims)));
  return `s1.${body}.${b64url(await hmac(env.ACCOUNT_SECRET!, "session", `s1.${body}`))}`;
}

/** The user id of a session that is ours, not run out, and of the generation the account is in now; otherwise null. */
export async function verifySession(env: Env, session: unknown): Promise<string | null> {
  const parts = typeof session === "string" && session.length <= 512 ? session.split(".") : [];
  if (parts.length !== 3 || parts[0] !== "s1" || !env.ACCOUNT_SECRET) return null;
  const given = fromB64url(parts[2]);
  const claims = parseObject(fromB64url(parts[1])) as Partial<Claims> | null;
  if (!given || !claims) return null;
  if (!sameBytes(given, await hmac(env.ACCOUNT_SECRET, "session", `s1.${parts[1]}`))) return null;
  if (typeof claims.u !== "string" || typeof claims.g !== "number" || typeof claims.e !== "number" || claims.e < Date.now()) return null;
  return (await env.ACCOUNT.get(env.ACCOUNT.idFromName(claims.u)).generation()) === claims.g ? claims.u : null;
}

/**
 * The session in a request: a header. Never the address, which a log or a proxy keeps: the WebSocket of a room carries it in its
 * `join` message (a browser cannot set headers on a WebSocket, and has no need to).
 */
export function sessionOf(request: Request): string {
  return request.headers.get("X-Sapoche-Session") ?? "";
}

// ------------------------------------------------------------------------------------------------------ the key

/** What the store holds of a key: the version of the secret that wrapped it, the nonce, and the sealed key with its tag. */
interface Wrapped {
  v: number;
  n: string;
  c: string;
}

const SECRET_VERSION = 1;

async function wrapKey(env: Env, user: string, code: string): Promise<Wrapped> {
  const key = await crypto.subtle.importKey("raw", await hkdf(env.ACCOUNT_SECRET!, `sapoche-account/wrap/${SECRET_VERSION}`), "AES-GCM", false, ["encrypt"]);
  const nonce = crypto.getRandomValues(new Uint8Array(12));
  const sealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce, additionalData: encoder.encode(user) }, key, encoder.encode(code));
  return { v: SECRET_VERSION, n: b64url(nonce), c: b64url(sealed) };
}

async function unwrapKey(env: Env, user: string, wrapped: Wrapped): Promise<string | null> {
  const nonce = fromB64url(wrapped.n);
  const sealed = fromB64url(wrapped.c);
  if (!nonce || !sealed || wrapped.v !== SECRET_VERSION) return null;
  try {
    const key = await crypto.subtle.importKey("raw", await hkdf(env.ACCOUNT_SECRET!, `sapoche-account/wrap/${wrapped.v}`), "AES-GCM", false, ["decrypt"]);
    return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: nonce, additionalData: encoder.encode(user) }, key, sealed));
  } catch {
    return null;
  }
}

const BASE32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/** The 32 bytes of a key written as 52 letters and digits (the app's `SyncKey.parse`). */
function keyBytes(code: string): Bytes {
  const out: number[] = [];
  let bits = 0;
  let value = 0;
  for (const letter of code) {
    value = (value << 5) | BASE32.indexOf(letter);
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.push((value >> bits) & 0xff);
      value &= (1 << bits) - 1;
    }
  }
  return Uint8Array.from(out);
}

/** The branch of the key's HKDF that the apps use for [info]: the library takes the bytes, Connect the text of the code. */
async function branch(secret: Bytes, info: string): Promise<string> {
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  return hex(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt: new Uint8Array(0), info: encoder.encode(info) }, base, 256));
}

/**
 * Takes away everything the key of a person names on this server: the library with its old versions, and the cluster of Connect.
 * The library's address is closed for good (410), so that a phone that is lost or sold, and still has the key, cannot make it again.
 */
async function wipeKey(env: Env, code: string): Promise<void> {
  if (env.MEDIA) {
    await retireSync(env.MEDIA, await branch(keyBytes(code), "sapoche-sync/doc"));
    // The listening statistics (Recap) live beside the library under names of their own, from the same key
    await retireSync(env.MEDIA, await branch(keyBytes(code), "sapoche-sync/recap-doc"));
  }
  const text = encoder.encode(code);
  const cluster = await branch(text, "sapoche-connect/cluster");
  const token = await branch(text, "sapoche-connect/token");
  await env.CONNECT.get(env.CONNECT.idFromName(cluster)).wipe(token);
}

// ------------------------------------------------------------------------------------------- the store, one per person

/**
 * What the server keeps of one person, under their user id: the generation (a number that only grows), and the wrapped key.
 * The tests and the apps never reach this object but through the routes below.
 */
export class Account extends DurableObject<Env> {
  async generation(): Promise<number> {
    return (await this.ctx.storage.get<number>("gen")) ?? 0;
  }

  /** Raises the generation if it is still [expected]; the new one, or null. */
  async bump(expected: number): Promise<number | null> {
    const now = await this.generation();
    if (now !== expected) return null;
    await this.ctx.storage.put("gen", now + 1);
    return now + 1;
  }

  async key(): Promise<Wrapped | null> {
    return (await this.ctx.storage.get<Wrapped>("key")) ?? null;
  }

  /** Keeps [wrapped]; with [onlyIfNone] it is kept only if there is no key yet. False when it was not kept. */
  async setKey(wrapped: Wrapped, onlyIfNone: boolean): Promise<boolean> {
    if (onlyIfNone && (await this.ctx.storage.get("key"))) return false;
    await this.ctx.storage.put("key", wrapped);
    await this.ctx.storage.delete("optout");
    return true;
  }

  /** Whether the person asked the server not to hold the key (`dropKey`), so that a device that signs in later does not put it back. */
  async keyOptOut(): Promise<boolean> {
    return (await this.ctx.storage.get<boolean>("optout")) === true;
  }

  async dropKey(): Promise<void> {
    await this.ctx.storage.delete("key");
    await this.ctx.storage.put("optout", true);
  }

  /** Forgets the person; the generation stays, so that a session made before cannot work again after a new login. */
  async wipe(): Promise<void> {
    const gen = await this.generation();
    await this.ctx.storage.deleteAll();
    await this.ctx.storage.put("gen", gen + 1);
  }
}

// ----------------------------------------------------------------------------------------------------- the routes

async function readBody(request: Request): Promise<Record<string, unknown> | null> {
  const text = await request.text();
  if (text.length > MAX_BODY) return null;
  try {
    const value = JSON.parse(text);
    return typeof value === "object" && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

export async function serveAccount(request: Request, env: Env, url: URL, match: RegExpMatchArray): Promise<Response> {
  if (!env.ACCOUNT_SECRET || !env.GOOGLE_CLIENT_IDS) return refuse(503, "accounts_not_set_up");
  const part = match[1];
  const done = (response: Response): Response => {
    logEvent("account", { route: part ?? "root", method: request.method, status: response.status });
    return response;
  };

  // Signing a device in from another one: the one that asks has no session, the one that answers does (pair.ts)
  if (part !== undefined && part.startsWith("pair")) {
    const mine = request.method === "PUT" ? ((await verifySession(env, sessionOf(request))) ? sessionOf(request) : null) : null;
    return done(await servePair(request, env, part.slice(5).toUpperCase(), mine));
  }

  if (part === "session") {
    if (request.method !== "POST") return done(refuse(405, "method"));
    const body = await readBody(request);
    if (!body) return done(refuse(400, "bad_body"));
    // A device that is logged in renews its session without Google; one that is not shows a token of Google
    let user: string | null;
    if (typeof body.session === "string") {
      user = await verifySession(env, body.session);
    } else {
      const sub = typeof body.idToken === "string" ? await verifyGoogleToken(env, body.idToken) : null;
      user = sub ? await userId(env.ACCOUNT_SECRET, sub) : null;
    }
    if (!user) return done(refuse(401, "bad_token"));
    const store = env.ACCOUNT.get(env.ACCOUNT.idFromName(user));
    const gen = await store.generation();
    const expires = Date.now() + SESSION_MS;
    const session = await makeSession(env, { u: user, g: gen, e: expires });
    return done(json({ session, expires, hasKey: (await store.key()) !== null, keyOptOut: await store.keyOptOut() }));
  }

  const user = await verifySession(env, sessionOf(request));
  if (!user) return done(refuse(401, "bad_session"));
  const store = env.ACCOUNT.get(env.ACCOUNT.idFromName(user));

  if (part === "key") {
    if (request.method === "GET") {
      const wrapped = await store.key();
      if (!wrapped) return done(refuse(404, "no_key"));
      const code = await unwrapKey(env, user, wrapped);
      return done(code ? json({ key: code }) : refuse(500, "unwrap_failed"));
    }
    if (request.method === "PUT") {
      const body = await readBody(request);
      const code = typeof body?.key === "string" ? body.key.toUpperCase().replace(/[\s-]/g, "") : "";
      if (!KEY_CODE.test(code)) return done(refuse(400, "bad_key"));
      // With `rotate` the key that was there is replaced for good (the person signed out of every device): what it names, the library
      // and the cluster of Connect, is taken away and its address closed. The device has put the library up under the new key first
      const before = body?.rotate === true && body?.replace === true ? await store.key() : null;
      const oldCode = before ? await unwrapKey(env, user, before) : null;
      // Without `replace` a key that is there is not touched: a device that has a different one is told, and asks the person
      const stored = await store.setKey(await wrapKey(env, user, code), body?.replace !== true);
      if (stored) {
        if (oldCode && oldCode !== code) await wipeKey(env, oldCode);
        return done(new Response(null, { status: 204, headers: NO_STORE }));
      }
      const wrapped = await store.key();
      return done((wrapped && (await unwrapKey(env, user, wrapped))) === code ? new Response(null, { status: 204, headers: NO_STORE }) : refuse(409, "other_key"));
    }
    if (request.method === "DELETE") {
      await store.dropKey();
      return done(new Response(null, { status: 204, headers: NO_STORE }));
    }
    return done(refuse(405, "method"));
  }

  if (part === "revoke") {
    if (request.method !== "POST") return done(refuse(405, "method"));
    // The session just checked is of the generation now in force; two devices that ask at once: the second one's session is
    // already of an older generation, and is refused above
    const next = await store.bump(await store.generation());
    if (next === null) return done(refuse(409, "gen_changed"));
    return done(json({ session: await makeSession(env, { u: user, g: next, e: Date.now() + SESSION_MS }) }));
  }

  if (request.method !== "DELETE") return done(refuse(405, "method"));
  // The library and the cluster first: the key that names them is in the store, and it goes last
  const wrapped = await store.key();
  const code = wrapped ? await unwrapKey(env, user, wrapped) : null;
  if (code) await wipeKey(env, code);
  await store.wipe();
  return done(new Response(null, { status: 204, headers: NO_STORE }));
}
