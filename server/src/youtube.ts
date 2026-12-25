/**
 * YouTube Music for browsers. A page cannot ask `music.youtube.com` itself (no CORS), and the app on a phone does not
 * need this: it asks directly. So the web app asks here, and the Worker asks YouTube Music in its name.
 *
 * It is not an open proxy: it needs the room key like every other route, takes only the endpoints the app reads (six),
 * only POST, only a small JSON body, and always asks one of a few fixed addresses of YouTube.
 */

import { errorText, logEvent } from "./log";

/** The endpoints of `youtubei/v1` that `MusicClient` uses, and `comments`, which is the `next` of the website. */
export const YOUTUBE_ROUTE = /^\/yt\/(browse|search|next|player|comments|music\/get_search_suggestions)$/;

const MUSIC = "https://music.youtube.com";

/**
 * YouTube Music does not carry the comments of a song; the website does. Its answer to `next` is the same endpoint
 * under another host, so it has a name of its own here.
 */
const WEBSITE = "https://www.youtube.com";

/** Gives the same answers as both, by the client that the body names. */
const API = "https://youtubei.googleapis.com";

/** How long one address has to begin its answer. */
const ANSWER_MS = 6000;

/** The same browser name the apps give, so that YouTube sees one kind of caller. */
const USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; rv:128.0) Gecko/20100101 Firefox/128.0";

/** A request of the app is a few hundred bytes (a query, a token); anything near this is not one. */
export const MAX_BODY_BYTES = 8 * 1024;

export async function serveYoutube(request: Request, endpoint: string): Promise<Response> {
  if (request.method !== "POST") {
    return new Response("Method not allowed", { status: 405, headers: { Allow: "POST" } });
  }
  const body = await request.text();
  if (new TextEncoder().encode(body).length > MAX_BODY_BYTES) {
    return new Response("Request too large", { status: 413 });
  }
  try {
    JSON.parse(body);
  } catch {
    return new Response("Body is not JSON", { status: 400 });
  }

  // YouTube turns away part of what comes from the addresses Cloudflare asks from, which every site on it shares: asked
  // again, and under another name, it mostly answers
  const site = endpoint === "comments" ? WEBSITE : MUSIC;
  const path = endpoint === "comments" ? "next" : endpoint;
  const refusals: string[] = [];
  for (const host of [site, API, site]) {
    let reply: Response;
    const late = new AbortController();
    const timer = setTimeout(() => late.abort(), ANSWER_MS);
    try {
      reply = await fetch(`${host}/youtubei/v1/${path}?prettyPrint=false`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Origin: site, "User-Agent": USER_AGENT },
        body,
        signal: late.signal,
      });
    } catch (error) {
      refusals.push(late.signal.aborted ? "late" : "unreachable");
      logEvent("youtube_unreachable", { endpoint, error: errorText(error) });
      continue;
    } finally {
      // Only the wait for the answer is limited, not the reading of it
      clearTimeout(timer);
    }
    if (reply.ok) {
      if (refusals.length > 0) logEvent("youtube_refused", { endpoint, refusals: refusals.join(","), answered: true });
      return new Response(reply.body, {
        headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
      });
    }
    await reply.body?.cancel();
    refusals.push(String(reply.status));
    // The request itself is wrong: no other address will like it better
    if (reply.status === 400) break;
  }
  logEvent("youtube_refused", { endpoint, refusals: refusals.join(","), answered: false });
  // The app tells "YouTube Music said no" from "the server is down" by the status, and writes the reason in its log
  return new Response(`YouTube Music answered ${refusals.join(", ")}`, { status: 502 });
}
