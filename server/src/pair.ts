import { DurableObject } from "cloudflare:workers";

/**
 * Signing a device in from another one (docs/plans/2026-12-01-google-account.md, Q5 and N3): a TV, or a phone that has no
 * Google, cannot sign in itself. It asks for a short code and shows it; a device that is signed in is given the code by the
 * person, and leaves its session here for the first one to take. Nothing of it needs Google, and the server learns nothing it
 * could not make itself: it signs sessions.
 *
 * - `POST /account/pair` (the device to sign in): a code and a secret that only this device knows. Reading needs the secret, so
 *   that whoever guesses the code can at most put a session in, and never read what a person has left.
 * - `PUT /account/pair/<code>` (the signed-in device, with its session): leaves the session and what the screen shows.
 * - `GET /account/pair/<code>` (the first, with the secret): takes it, once.
 * A code lives ten minutes, and is used once.
 */
export const PAIR_CODE = /^[A-HJ-NP-Z2-9]{8}$/;
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const TTL_MS = 10 * 60 * 1000;
const MAX_FIELD = 300;

const NO_STORE = { "Cache-Control": "no-store" };
const json = (body: unknown, status = 200) => Response.json(body, { status, headers: NO_STORE });
const refuse = (status: number, error: string) => json({ error }, status);

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function newCode(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  return Array.from(bytes, (b) => ALPHABET[b % ALPHABET.length]).join("");
}

function newSecret(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export type Taken = { state: "unknown" } | { state: "wrong" } | { state: "pending" } | { state: "done"; payload: string };

/** One per code. */
export class Pair extends DurableObject<Env> {
  /** Makes the code, for the one whose secret hashes to [hash]. False when the code is taken already. */
  async open(hash: string): Promise<boolean> {
    if ((await this.ctx.storage.get("hash")) !== undefined) return false;
    await this.ctx.storage.put("hash", hash);
    await this.ctx.storage.setAlarm(Date.now() + TTL_MS);
    return true;
  }

  /** Leaves [payload] for the one that holds the secret. */
  async fill(payload: string): Promise<"ok" | "unknown" | "taken"> {
    if ((await this.ctx.storage.get("hash")) === undefined) return "unknown";
    if ((await this.ctx.storage.get("payload")) !== undefined) return "taken";
    await this.ctx.storage.put("payload", payload);
    return "ok";
  }

  /** Takes what was left, once, for the one whose secret hashes to [hash]. */
  async take(hash: string): Promise<Taken> {
    const stored = await this.ctx.storage.get<string>("hash");
    if (stored === undefined) return { state: "unknown" };
    if (stored !== hash) return { state: "wrong" };
    const payload = await this.ctx.storage.get<string>("payload");
    if (payload === undefined) return { state: "pending" };
    await this.ctx.storage.deleteAll();
    await this.ctx.storage.deleteAlarm();
    return { state: "done", payload };
  }

  async alarm(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }
}

function field(value: unknown): string {
  return typeof value === "string" ? value.slice(0, MAX_FIELD) : "";
}

/**
 * The routes of `/account/pair`. [code] is empty for the one that makes a code; [session] is the session of the device that
 * leaves one (null if it has none, or a bad one), and is only looked at for `PUT`.
 */
export async function servePair(request: Request, env: Env, code: string, session: string | null): Promise<Response> {
  if (code === "") {
    if (request.method !== "POST") return refuse(405, "method");
    const secret = newSecret();
    const hash = await sha256(secret);
    for (let tries = 0; tries < 4; tries++) {
      const fresh = newCode();
      if (await env.PAIR.get(env.PAIR.idFromName(fresh)).open(hash)) return json({ code: fresh, secret, ttl: TTL_MS / 1000 });
    }
    return refuse(503, "busy");
  }
  if (!PAIR_CODE.test(code)) return refuse(400, "bad_code");
  const store = env.PAIR.get(env.PAIR.idFromName(code));

  if (request.method === "PUT") {
    if (!session) return refuse(401, "bad_session");
    let body: Record<string, unknown> = {};
    try {
      const text = await request.text();
      if (text.length > 4096) return refuse(400, "bad_body");
      const value = text === "" ? {} : JSON.parse(text);
      if (typeof value === "object" && value !== null && !Array.isArray(value)) body = value as Record<string, unknown>;
    } catch {
      return refuse(400, "bad_body");
    }
    const filled = await store.fill(JSON.stringify({ session, name: field(body.name), email: field(body.email), photo: field(body.photo) }));
    if (filled === "unknown") return refuse(404, "unknown_code");
    return filled === "taken" ? refuse(409, "taken") : new Response(null, { status: 204, headers: NO_STORE });
  }

  if (request.method === "GET") {
    const secret = request.headers.get("X-Sapoche-Pair") ?? "";
    const taken = await store.take(await sha256(secret));
    if (taken.state === "unknown") return refuse(404, "unknown_code");
    if (taken.state === "wrong") return refuse(403, "wrong_secret");
    if (taken.state === "pending") return new Response(null, { status: 204, headers: NO_STORE });
    return new Response(taken.payload, { status: 200, headers: { ...NO_STORE, "Content-Type": "application/json" } });
  }
  return refuse(405, "method");
}
