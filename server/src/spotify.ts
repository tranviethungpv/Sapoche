/**
 * Spotify public embed reader for browsers (B1). A browser cannot read `open.spotify.com` directly (no CORS),
 * while mobile apps ask directly. Only two fixed hosts (`open.spotify.com`, `spotify.link`), GET only, room key
 * required, nothing stored.
 */

export const SPOTIFY_EMBED_ROUTE = /^\/spotify\/embed\/(playlist|album|track|artist)\/([A-Za-z0-9]{22})$/;
export const SPOTIFY_RESOLVE_ROUTE = "/spotify/resolve";

const USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; rv:128.0) Gecko/20100101 Firefox/128.0";
const ALLOWED_LANGS = new Set(["en", "zh-TW", "ja", "ko", "vi"]);

export interface SpotifyEmbedTrack {
  title: string;
  subtitle: string;
  artists: string[];
  durationMs: number;
  explicit: boolean;
  uri?: string;
}

export interface SpotifyEmbedPayload {
  type: string;
  title: string;
  totalCount: number;
  tracks: SpotifyEmbedTrack[];
}

export function extractSpotifyEmbed(html: string, fallbackType: string): SpotifyEmbedPayload | null {
  const m = html.match(/<script\s+id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
  if (!m) return null;
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(m[1]) as Record<string, unknown>;
  } catch {
    return null;
  }
  const props = data.props as Record<string, unknown> | undefined;
  const pageProps = props?.pageProps as Record<string, unknown> | undefined;
  const state = pageProps?.state as Record<string, unknown> | undefined;
  const inner = state?.data as Record<string, unknown> | undefined;
  const entity = inner?.entity as Record<string, unknown> | undefined;
  if (!entity) return null;

  const type = typeof entity.type === "string" ? entity.type : fallbackType;
  const title = (typeof entity.name === "string" && entity.name) || (typeof entity.title === "string" && entity.title) || "";
  const tracks: SpotifyEmbedTrack[] = [];

  if (Array.isArray(entity.trackList)) {
    for (const raw of entity.trackList) {
      if (!raw || typeof raw !== "object") continue;
      const item = raw as Record<string, unknown>;
      const tTitle = typeof item.title === "string" ? item.title.trim() : "";
      if (!tTitle) continue;
      const subtitle = typeof item.subtitle === "string" ? item.subtitle.replace(/\u00A0/g, " ").trim() : "";
      const artists = subtitle
        ? subtitle.split(/\s*,\s*/).map((s) => s.trim()).filter(Boolean)
        : [];
      const dur = typeof item.duration === "number" ? Math.round(item.duration) : 0;
      tracks.push({
        title: tTitle,
        subtitle,
        artists,
        durationMs: dur,
        explicit: item.isExplicit === true,
        uri: typeof item.uri === "string" ? item.uri : undefined,
      });
    }
  } else if (type === "track" && title) {
    const rawArtists = Array.isArray(entity.artists) ? entity.artists : [];
    const artists = rawArtists
      .map((a) => (a && typeof a === "object" && typeof (a as Record<string, unknown>).name === "string" ? String((a as Record<string, unknown>).name).trim() : ""))
      .filter(Boolean);
    const dur = typeof entity.duration === "number" ? Math.round(entity.duration) : 0;
    tracks.push({
      title,
      subtitle: artists.join(", "),
      artists,
      durationMs: dur,
      explicit: entity.isExplicit === true,
      uri: typeof entity.uri === "string" ? entity.uri : undefined,
    });
  }

  return { type, title, totalCount: tracks.length, tracks };
}

export function extractSongCount(html: string): number | null {
  const m = html.match(/name="music:song_count"\s+content="(\d+)"/i) || html.match(/content="(\d+)"\s+name="music:song_count"/i);
  if (!m) return null;
  const n = Number.parseInt(m[1], 10);
  return Number.isFinite(n) && n > 0 ? n : null;
}

export async function serveSpotifyEmbed(request: Request, type: string, id: string): Promise<Response> {
  if (request.method !== "GET") {
    return new Response("Method not allowed", { status: 405, headers: { Allow: "GET" } });
  }
  const url = new URL(request.url);
  const langParam = url.searchParams.get("lang") ?? "en";
  const lang = ALLOWED_LANGS.has(langParam) ? langParam : "en";

  let reply: Response;
  try {
    reply = await fetch(`https://open.spotify.com/embed/${type}/${id}`, {
      method: "GET",
      headers: { "User-Agent": USER_AGENT, "Accept-Language": lang },
    });
  } catch {
    return new Response("Spotify cannot be reached", { status: 502 });
  }
  if (!reply.ok) {
    return new Response(`Spotify answered ${reply.status}`, { status: 502 });
  }
  const html = await reply.text();
  const payload = extractSpotifyEmbed(html, type);
  if (!payload) {
    return new Response("Spotify layout changed", { status: 502 });
  }
  if (type === "playlist" && payload.tracks.length >= 100) {
    try {
      const full = await fetch(`https://open.spotify.com/playlist/${id}`, {
        method: "GET",
        headers: { "User-Agent": USER_AGENT, "Accept-Language": "en" },
      });
      if (full.ok) {
        const total = extractSongCount(await full.text());
        if (total && total > payload.totalCount) payload.totalCount = total;
      }
    } catch {
      // Best-effort total count only
    }
  }
  return Response.json(payload, { headers: { "Cache-Control": "no-store" } });
}

export async function serveSpotifyResolve(request: Request): Promise<Response> {
  if (request.method !== "GET") {
    return new Response("Method not allowed", { status: 405, headers: { Allow: "GET" } });
  }
  const raw = new URL(request.url).searchParams.get("url") ?? "";
  let target: URL;
  try {
    target = new URL(raw);
  } catch {
    return new Response("Bad link", { status: 400 });
  }
  if (target.protocol !== "https:" || (target.hostname !== "spotify.link" && target.hostname !== "open.spotify.com")) {
    return new Response("Unsupported host", { status: 400 });
  }
  try {
    const res = await fetch(target.toString(), { method: "GET", redirect: "follow", headers: { "User-Agent": USER_AGENT } });
    return Response.json({ url: res.url }, { headers: { "Cache-Control": "no-store" } });
  } catch {
    return new Response("Spotify cannot be reached", { status: 502 });
  }
}
