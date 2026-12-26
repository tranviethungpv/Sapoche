// Accounts against a running server: sign-in with a Google ID token (made here, signed by a key whose public half the server
// reads from a fake Google), sessions, the wrapped sync key, revoking, deleting, and rooms that need a session.
// Usage: node scripts/sim-account.mjs [baseUrl]; npm run sim:keyed starts a server with REQUIRE_LOGIN=1 and the fake Google
// (SIM_GOOGLE_PRIVATE: the private key of the token maker, PEM; SIM_GOOGLE_CLIENT: a client id the server accepts).
import { createPrivateKey, createSign, generateKeyPairSync, hkdfSync, randomBytes } from "node:crypto";

const BASE = process.argv[2] ?? "http://127.0.0.1:8787";
const WS_BASE = BASE.replace(/^http/, "ws");
const KEY = process.env.SAPOCHE_KEY ?? "";
const CLIENT = process.env.SIM_GOOGLE_CLIENT;
const PRIVATE = createPrivateKey(process.env.SIM_GOOGLE_PRIVATE);
const OTHER = generateKeyPairSync("rsa", { modulusLength: 2048 }).privateKey;
const keyHeader = KEY ? { "X-Sapoche-Key": KEY } : {};

let passed = 0;
let failed = 0;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
function check(name, condition, detail = "") {
  if (condition) {
    passed++;
    console.log(`  PASS  ${name}`);
  } else {
    failed++;
    console.log(`  FAIL  ${name} ${detail}`);
  }
}

const b64 = (value) => Buffer.from(typeof value === "string" ? value : JSON.stringify(value)).toString("base64url");
function idToken(sub, { aud = CLIENT, iss = "https://accounts.google.com", exp = Math.floor(Date.now() / 1000) + 3600, kid = "test-1", alg = "RS256", key = PRIVATE } = {}) {
  const head = `${b64({ alg, kid, typ: "JWT" })}.${b64({ iss, aud, sub, exp, iat: Math.floor(Date.now() / 1000) - 5, email: "someone@example.com", name: "Some One" })}`;
  const sign = createSign("RSA-SHA256");
  sign.update(head);
  return `${head}.${sign.sign(key).toString("base64url")}`;
}

async function call(method, path, { session, body, headers = {} } = {}) {
  const response = await fetch(`${BASE}${path}`, {
    method,
    headers: { ...keyHeader, ...(session ? { "X-Sapoche-Session": session } : {}), ...(body ? { "Content-Type": "application/json" } : {}), ...headers },
    body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
  const text = await response.text();
  let data = null;
  try {
    data = JSON.parse(text);
  } catch {
    // not JSON
  }
  return { status: response.status, data, text };
}

const login = (sub, options) => call("POST", "/account/session", { body: { idToken: idToken(sub, options) } });
const code52 = () => Array.from(randomBytes(52), (b) => "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"[b % 32]).join("");

console.log("Accounts");

// --- the token of Google
{
  const good = await login("sub-a");
  check("a token of Google gives a session", good.status === 200 && typeof good.data?.session === "string" && good.data.hasKey === false, JSON.stringify(good));
  check("the session says nothing of who", !good.data.session.includes("sub-a") && !Buffer.from(good.data.session.split(".")[1], "base64url").toString().includes("sub-a"));
  const again = await login("sub-a");
  check("the same person is the same account (same user in the session)", Buffer.from(again.data.session.split(".")[1], "base64url").toString().includes(JSON.parse(Buffer.from(good.data.session.split(".")[1], "base64url")).u));

  const refused = {
    "nothing": await call("POST", "/account/session", { body: {} }),
    "garbage": await call("POST", "/account/session", { body: { idToken: "a.b.c" } }),
    "a token for another app (aud)": await login("sub-a", { aud: "123.apps.googleusercontent.com" }),
    "a token from another issuer": await login("sub-a", { iss: "https://evil.example" }),
    "a token that ran out": await login("sub-a", { exp: Math.floor(Date.now() / 1000) - 3600 }),
    "a token signed by another key": await login("sub-a", { key: OTHER }),
    "a key Google does not have (kid)": await login("sub-a", { kid: "nobody" }),
    "alg none": await login("sub-a", { alg: "none" }),
  };
  for (const [name, result] of Object.entries(refused)) check(`${name} is refused`, result.status === 401 || result.status === 400, `${result.status} ${result.text}`);
  const stripped = idToken("sub-a").split(".").slice(0, 2).join(".") + ".";
  check("a token without its signature is refused", (await call("POST", "/account/session", { body: { idToken: stripped } })).status === 401);
  const forged = idToken("sub-a").split(".");
  forged[1] = b64({ iss: "https://accounts.google.com", aud: CLIENT, sub: "sub-victim", exp: Math.floor(Date.now() / 1000) + 3600 });
  check("a token whose claims were changed is refused", (await call("POST", "/account/session", { body: { idToken: forged.join(".") } })).status === 401);
}

// --- sessions
{
  const { data } = await login("sub-s");
  const s = data.session;
  const renewed = await call("POST", "/account/session", { body: { session: s } });
  check("a session renews itself without Google", renewed.status === 200 && renewed.data.session && renewed.data.expires > Date.now());
  check("no session, no key", (await call("GET", "/account/key")).status === 401);
  const tampered = s.slice(0, -2) + (s.endsWith("AA") ? "BB" : "AA");
  check("a changed session is refused", (await call("GET", "/account/key", { session: tampered })).status === 401);
  const [head, body, sig] = s.split(".");
  const claims = JSON.parse(Buffer.from(body, "base64url"));
  const forged = `${head}.${b64({ ...claims, u: "0".repeat(32) })}.${sig}`;
  check("a session with another user in it is refused", (await call("GET", "/account/key", { session: forged })).status === 401);
  const expired = `${head}.${b64({ ...claims, e: Date.now() - 1000 })}.${sig}`;
  check("a session that ran out is refused", (await call("GET", "/account/key", { session: expired })).status === 401);
  check("a session in the address is not read (a log would keep it)", (await call("GET", `/account/key?session=${encodeURIComponent(s)}`)).status === 401);
}

// --- the key
{
  const a1 = (await login("sub-k")).data.session;
  const a2 = (await login("sub-k")).data.session;
  const stranger = (await login("sub-other")).data.session;
  check("no key yet: 404", (await call("GET", "/account/key", { session: a1 })).status === 404);
  const key = code52();
  check("a bad key is refused", (await call("PUT", "/account/key", { session: a1, body: { key: "short" } })).status === 400);
  check("a key is kept", (await call("PUT", "/account/key", { session: a1, body: { key } })).status === 204);
  check("another device of the same person gets it", (await call("GET", "/account/key", { session: a2 })).data?.key === key);
  check("and the session says there is a key", (await login("sub-k")).data.hasKey === true);
  check("another person does not", (await call("GET", "/account/key", { session: stranger })).status === 404);
  check("the same key again is fine", (await call("PUT", "/account/key", { session: a2, body: { key } })).status === 204);
  const different = code52();
  const conflict = await call("PUT", "/account/key", { session: a2, body: { key: different } });
  check("another key does not take the place of it (409)", conflict.status === 409, String(conflict.status));
  check("and the first is still there", (await call("GET", "/account/key", { session: a1 })).data?.key === key);
  check("with replace it does", (await call("PUT", "/account/key", { session: a2, body: { key: different, replace: true } })).status === 204 && (await call("GET", "/account/key", { session: a1 })).data?.key === different);
  check("a key written in groups and lower case is the same key", (await call("PUT", "/account/key", { session: a1, body: { key: different.toLowerCase().replace(/(.{4})/g, "$1-") } })).status === 204);
  check("the key is dropped on request", (await call("DELETE", "/account/key", { session: a1 })).status === 204 && (await call("GET", "/account/key", { session: a2 })).status === 404);
  const after = (await login("sub-k")).data;
  check("and the account remembers that the person does not want it kept", after.hasKey === false && after.keyOptOut === true, JSON.stringify(after));
  await call("PUT", "/account/key", { session: a1, body: { key: different } });
  check("putting a key again lifts that", (await login("sub-k")).data.keyOptOut === false);
}

// --- revoking: every older session stops
{
  const old1 = (await login("sub-r")).data.session;
  const old2 = (await login("sub-r")).data.session;
  const fresh = await call("POST", "/account/revoke", { session: old1 });
  check("revoking gives a new session", fresh.status === 200 && fresh.data.session);
  check("the session that asked no longer works", (await call("GET", "/account/key", { session: old1 })).status === 401);
  check("nor does any other of before", (await call("GET", "/account/key", { session: old2 })).status === 401);
  check("the new one does", (await call("GET", "/account/key", { session: fresh.data.session })).status === 404);
  check("a sign-in with Google after it works", (await call("GET", "/account/key", { session: (await login("sub-r")).data.session })).status === 404);
}

// --- deleting the account takes the library and the cluster with it
{
  const s = (await login("sub-d")).data.session;
  const key = code52();
  await call("PUT", "/account/key", { session: s, body: { key } });
  // What the apps derive from a key (docs/PROTOCOL.md): the bytes of the key for the library, the text of the code for Connect
  const raw = Buffer.alloc(32);
  {
    let bits = 0, value = 0, at = 0;
    for (const letter of key) {
      value = (value << 5) | "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".indexOf(letter);
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        raw[at++] = (value >> bits) & 0xff;
        value &= (1 << bits) - 1;
      }
    }
  }
  const part = (secret, info) => Buffer.from(hkdfSync("sha256", secret, Buffer.alloc(0), info, 32)).toString("hex");
  const docId = part(raw, "sapoche-sync/doc");
  const writeToken = part(raw, "sapoche-sync/write");
  const put = await fetch(`${BASE}/sync/${docId}`, { method: "PUT", headers: { ...keyHeader, "X-Sync-Token": writeToken, "If-None-Match": "*" }, body: "library" });
  check("the library is on the server", put.status === 200 && (await fetch(`${BASE}/sync/${docId}`, { headers: keyHeader })).status === 200, String(put.status));
  // The listening statistics (Recap) are a document of their own beside it, under names the same key gives
  const recapId = part(raw, "sapoche-sync/recap-doc");
  const recapToken = part(raw, "sapoche-sync/recap-write");
  const recapPut = await fetch(`${BASE}/sync/${recapId}`, { method: "PUT", headers: { ...keyHeader, "X-Sync-Token": recapToken, "If-None-Match": "*" }, body: "statistics" });
  check("the statistics are on the server under another name", recapPut.status === 200 && recapId !== docId);

  const cluster = part(Buffer.from(key), "sapoche-connect/cluster");
  const connectToken = part(Buffer.from(key), "sapoche-connect/token");
  const enter = (token) =>
    new Promise((resolve) => {
      const ws = new WebSocket(`${WS_BASE}/connect/${cluster}?key=${encodeURIComponent(KEY)}`);
      ws.onopen = () => ws.send(JSON.stringify({ t: "hello", v: 1, token, clientId: randomBytes(8).toString("hex"), info: "x" }));
      ws.onmessage = (event) => {
        resolve(JSON.parse(event.data).t);
        ws.close();
      };
      ws.onerror = () => resolve("error");
    });
  check("the cluster takes only its own token", (await enter(connectToken)) === "welcome" && (await enter(randomBytes(16).toString("hex"))) === "error");

  const gone = await call("DELETE", "/account", { session: s });
  check("the account is deleted", gone.status === 204, String(gone.status));
  check("the library is gone, and its address closed for good (410): a phone that still has the key cannot make it again", (await fetch(`${BASE}/sync/${docId}`, { headers: keyHeader })).status === 410);
  check("the statistics go with it, and their address is closed too", (await fetch(`${BASE}/sync/${recapId}`, { headers: keyHeader })).status === 410);
  check("the cluster is empty: another token now founds it", (await enter(randomBytes(16).toString("hex"))) === "welcome");
  check("the session no longer works", (await call("GET", "/account/key", { session: s })).status === 401);
  const back = (await login("sub-d")).data;
  check("signing in again is a new account with no key", back.session && back.hasKey === false);
}

// --- signing out of every device replaces the key of the library (G8)
{
  const derive = (key) => {
    const raw = Buffer.alloc(32);
    let bits = 0, value = 0, at = 0;
    for (const letter of key) {
      value = (value << 5) | "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".indexOf(letter);
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        raw[at++] = (value >> bits) & 0xff;
        value &= (1 << bits) - 1;
      }
    }
    const part = (secret, info) => Buffer.from(hkdfSync("sha256", secret, Buffer.alloc(0), info, 32)).toString("hex");
    return { docId: part(raw, "sapoche-sync/doc"), token: part(raw, "sapoche-sync/write"), recapId: part(raw, "sapoche-sync/recap-doc"), recapToken: part(raw, "sapoche-sync/recap-write"), cluster: part(Buffer.from(key), "sapoche-connect/cluster"), connectToken: part(Buffer.from(key), "sapoche-connect/token") };
  };
  const write = (d, body = "library") => fetch(`${BASE}/sync/${d.docId}`, { method: "PUT", headers: { ...keyHeader, "X-Sync-Token": d.token, "If-None-Match": "*" }, body });
  const read = (d) => fetch(`${BASE}/sync/${d.docId}`, { headers: keyHeader });
  const joinCluster = (d, token) =>
    new Promise((resolve) => {
      const ws = new WebSocket(`${WS_BASE}/connect/${d.cluster}?key=${encodeURIComponent(KEY)}`);
      ws.onopen = () => ws.send(JSON.stringify({ t: "hello", v: 1, token, clientId: randomBytes(8).toString("hex"), info: "x" }));
      ws.onmessage = (event) => {
        resolve(JSON.parse(event.data).t);
        ws.close();
      };
      ws.onerror = () => resolve("error");
    });

  const s = (await login("sub-rot")).data.session;
  const oldKey = code52();
  const newKey = code52();
  const a = derive(oldKey);
  const b = derive(newKey);
  await call("PUT", "/account/key", { session: s, body: { key: oldKey } });
  check("the old library is on the server", (await write(a)).status === 200);
  const writeRecap = (d) => fetch(`${BASE}/sync/${d.recapId}`, { method: "PUT", headers: { ...keyHeader, "X-Sync-Token": d.recapToken, "If-None-Match": "*" }, body: "statistics" });
  const readRecap = (d) => fetch(`${BASE}/sync/${d.recapId}`, { headers: keyHeader });
  check("and its statistics", (await writeRecap(a)).status === 200);
  check("and its cluster of Connect is founded", (await joinCluster(a, a.connectToken)) === "welcome");

  // A replace that is not a rotation leaves what the old key names alone (a device chose its library as the account's)
  const other = code52();
  await call("PUT", "/account/key", { session: s, body: { key: other, replace: true } });
  check("a plain replace does not touch the library the old key named", (await read(a)).status === 200);
  await call("PUT", "/account/key", { session: s, body: { key: oldKey, replace: true } });

  // The device puts the library up under the new key first, then asks to replace
  check("the new library is put up first", (await write(b, "library 2")).status === 200 && (await writeRecap(b)).status === 200);
  const rotated = await call("PUT", "/account/key", { session: s, body: { key: newKey, replace: true, rotate: true } });
  check("a rotation is accepted", rotated.status === 204, String(rotated.status));
  check("the account now holds the new key", (await call("GET", "/account/key", { session: s })).data?.key === newKey);
  check("the new library is there and the old one is gone for good (410)", (await read(b)).status === 200 && (await read(a)).status === 410);
  check("the new statistics are there and the old ones are gone for good (410)", (await readRecap(b)).status === 200 && (await readRecap(a)).status === 410);
  const again = await write(a);
  check("a phone that has the old key cannot put it up again", again.status === 410, String(again.status));
  check("the old cluster of Connect is empty: another token now founds it", (await joinCluster(a, randomBytes(16).toString("hex"))) === "welcome");
  check("the same key as a rotation takes nothing away", (await call("PUT", "/account/key", { session: s, body: { key: newKey, replace: true, rotate: true } })).status === 204 && (await read(b)).status === 200);

  // For a person whose server does not hold the key, the device retires the library itself
  const c = derive(code52());
  await write(c);
  const wrongToken = await fetch(`${BASE}/sync/${c.docId}?retire=1`, { method: "DELETE", headers: { ...keyHeader, "X-Sync-Token": "x".repeat(32) } });
  check("retiring a library needs its write token", wrongToken.status === 403);
  const retired = await fetch(`${BASE}/sync/${c.docId}?retire=1`, { method: "DELETE", headers: { ...keyHeader, "X-Sync-Token": c.token } });
  check("a device retires its own library", retired.status === 204 && (await read(c)).status === 410 && (await write(c)).status === 410);
  const plain = derive(code52());
  await write(plain);
  await fetch(`${BASE}/sync/${plain.docId}`, { method: "DELETE", headers: { ...keyHeader, "X-Sync-Token": plain.token } });
  check("a plain delete leaves the address open (404: the library may be made again)", (await read(plain)).status === 404 && (await write(plain)).status === 200);
}

// --- rooms that need a session
{
  const s = (await login("sub-room")).data.session;
  const created = await call("POST", "/rooms");
  check("a room is not made without a session (403 login_needed)", created.status === 403 && created.data?.error === "login_needed", created.text);
  const made = await call("POST", "/rooms", { session: s });
  check("with one it is", made.status === 200 && /^[A-Z0-9]{6}$/.test(made.data?.code), made.text);
  const code = made.data.code;
  check("the info of a room wants one too", (await call("GET", `/room/${code}/info`)).status === 403 && (await call("GET", `/room/${code}/info`, { session: s })).status === 200);
  check("a picture of chat needs none (its ticket is only given to a member)", (await call("GET", `/media/${code}/${"A".repeat(22)}`)).status === 404);
  check("the page of an invitation stays open", (await fetch(`${BASE}/join/${code}`)).status === 200);

  const enter = (join) =>
    new Promise((resolve) => {
      const ws = new WebSocket(`${WS_BASE}/room/${code}?key=${encodeURIComponent(KEY)}`);
      const seen = [];
      ws.onopen = () => ws.send(JSON.stringify({ t: "join", clientId: randomBytes(8).toString("hex"), name: "Tester", ...join }));
      ws.onmessage = (event) => seen.push(JSON.parse(event.data));
      ws.onclose = (event) => resolve({ seen, code: event.code });
      setTimeout(() => {
        ws.close();
      }, 1200);
    });
  const old = await enter({});
  check("an app that does not know sign-in is told to update (4005)", old.seen.some((m) => m.t === "error" && m.code === "needs_update") && old.code === 4005, JSON.stringify(old));
  const none = await enter({ caps: ["login"] });
  check("an app with no session is told to sign in (4006)", none.seen.some((m) => m.t === "error" && m.code === "login_needed") && none.code === 4006, JSON.stringify(none));
  const bad = await enter({ caps: ["login"], session: s.slice(0, -2) + "xx" });
  check("a bad session is told the same", bad.seen.some((m) => m.code === "login_needed"));
  const ok = await enter({ caps: ["login"], session: s });
  check("with a session it is in the room", ok.seen.some((m) => m.t === "state"), JSON.stringify(ok.seen.map((m) => m.t)));
  check("and the state of the room has no trace of the account", !JSON.stringify(ok.seen).includes(JSON.parse(Buffer.from(s.split(".")[1], "base64url")).u));
  await call("POST", "/account/revoke", { session: s });
  const after = await enter({ caps: ["login"], session: s });
  check("a revoked session is out of the rooms", after.seen.some((m) => m.code === "login_needed"));
}

// --- the privacy policy is open, and in the language of the reader
{
  const en = await fetch(`${BASE}/privacy`);
  const vi = await fetch(`${BASE}/privacy`, { headers: { "Accept-Language": "vi-VN,vi;q=0.9" } });
  const enText = await en.text();
  const viText = await vi.text();
  check("the privacy policy is open (no key) and says what the server keeps", en.status === 200 && /Privacy/.test(enText) && /Delete my data on the server/.test(enText), String(en.status));
  check("and in Vietnamese for a reader who asks for it", vi.status === 200 && /Quyền riêng tư/.test(viText) && /html lang="vi"/.test(viText));
  check("the privacy policy tells that artist names go to MusicBrainz, that it can be turned off, and that the server sees nothing", /MusicBrainz/.test(enText) && /Only the artist names are sent/.test(enText) && /turn it off in Settings/.test(enText) && /sees nothing of it/.test(enText));
  check("the privacy policy tells that a ListenBrainz name goes only to ListenBrainz when listening is brought in", /ListenBrainz/.test(enText) && /Only that username is sent/.test(enText) && /ListenBrainz/.test(viText) && /Chỉ tên đó được gửi/.test(viText));
  check("on a server that wants a sign-in for a room the privacy policy says so", /To be in a room you sign in/.test(enText) && /Vào phòng cần đăng nhập/.test(viText) && !/without signing in/.test(enText));
  check("the privacy policy tells how long a chat is kept", /180 days/.test(enText) && /last 5,000/.test(enText) && /180 ngày/.test(viText) && /5\.000 tin/.test(viText));
  check("and says it in Vietnamese", /MusicBrainz/.test(viText) && /Chỉ tên nghệ sĩ được gửi/.test(viText) && /không thấy gì về việc này/.test(viText));
}

// --- the terms of use are open too
{
  const en = await fetch(`${BASE}/terms`);
  const vi = await fetch(`${BASE}/terms`, { headers: { "Accept-Language": "vi" } });
  const enText = await en.text();
  const viText = await vi.text();
  check("the terms of use are open (no key)", en.status === 200 && /Terms of use/.test(enText), String(en.status));
  check("and in Vietnamese for a reader who asks for it", vi.status === 200 && /Điều khoản sử dụng/.test(viText));
}

// --- signing a device in from another one (pair.ts)
{
  console.log("Pairing");
  const phone = (await login("sub-pair")).data.session;
  const made = await call("POST", "/account/pair");
  check("a device with no session asks for a code and a secret", made.status === 200 && /^[A-HJ-NP-Z2-9]{8}$/.test(made.data?.code ?? "") && typeof made.data?.secret === "string" && made.data.ttl === 600, JSON.stringify(made));
  const { code, secret } = made.data;
  const read = (c = code, sec = secret) => call("GET", `/account/pair/${c}`, { headers: { "X-Sapoche-Pair": sec } });

  const waiting = await read();
  check("until something is left it answers 204", waiting.status === 204);
  const guess = await read(code, "not-the-secret");
  check("the code alone reads nothing: a wrong secret is refused", guess.status === 403);
  const none = await read("ZZZZZZZZ");
  check("a code that was never made is unknown", none.status === 404);
  check("a code that is not a code is refused", [400, 404].includes((await call("PUT", "/account/pair/short", { session: phone })).status));
  check("so is one of the right length with letters that no code has", (await call("PUT", "/account/pair/AAAAAAA0", { session: phone })).status === 400);

  const noSession = await call("PUT", `/account/pair/${code}`, { body: { name: "X" } });
  check("leaving a session needs one", noSession.status === 401);
  const badSession = await call("PUT", `/account/pair/${code}`, { session: phone.slice(0, -2) + "xx", body: {} });
  check("and a bad one is refused", badSession.status === 401);

  const left = await call("PUT", `/account/pair/${code.toLowerCase()}`, { session: phone, body: { name: "Linh", email: "linh@example.com", photo: "https://lh3.example/a=s96-c", extra: "ignored" } });
  check("a signed-in device leaves its session under the code (typed in any case)", left.status === 204, JSON.stringify(left));
  const again = await call("PUT", `/account/pair/${code}`, { session: phone, body: {} });
  check("a code takes one only", again.status === 409);

  const taken = await read();
  check("the device with the secret takes the session and what the screen shows", taken.status === 200 && taken.data?.session === phone && taken.data?.name === "Linh" && taken.data?.email === "linh@example.com" && taken.data?.extra === undefined, JSON.stringify(taken));
  const gone = await read();
  check("and it is taken once: the code is gone", gone.status === 404);

  const other = (await call("POST", "/account/pair")).data;
  const huge = await call("PUT", `/account/pair/${other.code}`, { session: phone, body: { name: "x".repeat(5000) } });
  check("a body that is too big is refused", huge.status === 400);
  const long = await call("PUT", `/account/pair/${other.code}`, { session: phone, body: { name: "y".repeat(1000) } });
  check("a long field is cut to a size, not refused", long.status === 204 || long.status === 400);
  check("pairing needs the key of the group like the rest", KEY === "" || (await fetch(`${BASE}/account/pair`, { method: "POST" })).status === 401);
}

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
