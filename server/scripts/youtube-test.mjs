// How the YouTube Music route answers when YouTube turns the server away. Nothing here reaches YouTube.
import { registerHooks } from "node:module";

registerHooks({
  resolve: (name, context, next) => next(name.startsWith("./") && !/\.\w+$/.test(name) ? `${name}.ts` : name, context),
});
const { serveYoutube } = await import("../src/youtube.ts");

let failed = 0;
function check(name, ok) {
  console.log(`${ok ? "ok  " : "FAIL"} ${name}`);
  if (!ok) failed++;
}
console.log("YouTube Music route");
const log = console.log;
/** Serves one request while YouTube gives [answers] in turn: a status, or an Error for no connection. */
async function ask(endpoint, answers) {
  const asked = [];
  const lines = [];
  globalThis.fetch = async (url) => {
    asked.push(new URL(url));
    const answer = answers[asked.length - 1];
    if (answer instanceof Error) throw answer;
    return new Response(answer === 200 ? '{"ok":1}' : "no", { status: answer });
  };
  console.log = (line) => lines.push(JSON.parse(line));
  try {
    const reply = await serveYoutube(new Request("https://x/yt", { method: "POST", body: "{}" }), endpoint);
    return { status: reply.status, text: await reply.text(), asked, lines };
  } finally {
    console.log = log;
  }
}

let r = await ask("search", [200]);
check("an answer at once is asked for once and not logged", r.status === 200 && r.asked.length === 1 && r.lines.length === 0);
r = await ask("search", [429, 200]);
check("turned away, it asks under another name", r.status === 200 && r.text === '{"ok":1}' && r.asked[1].hostname !== r.asked[0].hostname);
check("and says so in the log", r.lines.length === 1 && r.lines[0].refusals === "429" && r.lines[0].answered === true);
r = await ask("browse", [new Error("connection lost"), 403, 200]);
check("a lost connection is tried again like a refusal", r.status === 200 && r.asked.length === 3);
r = await ask("search", [429, 403, 429]);
check("turned away each time, it gives up and tells why", r.status === 502 && r.asked.length === 3 && r.text === "YouTube Music answered 429, 403, 429");
r = await ask("next", [400]);
check("a request YouTube finds wrong is not sent again", r.status === 502 && r.asked.length === 1);
r = await ask("comments", [429, 200]);
check("the comments are asked of the website", r.asked[0].href.startsWith("https://www.youtube.com/youtubei/v1/next?") && r.asked[1].pathname === "/youtubei/v1/next");
if (failed) process.exit(1);
