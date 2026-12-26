import type { pageLanguage } from "./join-page";
import { CHAT_KEEP_DAYS, CHAT_KEEP_MAX } from "./room";

type Language = ReturnType<typeof pageLanguage>;

/** Stands in the texts for whether a room wants a sign-in, which is a setting of the server (REQUIRE_LOGIN). */
const LOGIN = "{login}";
const ROOM_LOGIN = {
  en: {
    needed: "To be in a room you sign in, so that the room knows a person is behind a device.",
    free: "You can be in a room without signing in.",
  },
  vi: {
    needed: "Vào phòng cần đăng nhập, để phòng biết có người thật sau mỗi máy.",
    free: "Bạn vào phòng được mà không cần đăng nhập.",
  },
};

/** The privacy policy of the accounts, in the words of what the server does (docs/plans/2026-12-01-google-account.md). The page Google's consent screen links to. */
const TEXTS = {
  en: {
    title: "Sapoche: privacy",
    heading: "Privacy",
    updated: "Updated 26 December 2026",
    intro: "Sapoche is a small app for listening to music together with friends. You can use it without an account. This page says what happens when you sign in with Google.",
    sections: [
      {
        h: "What Sapoche asks Google for",
        p: ["Only that you prove who you are: your Google account id, name, email address and picture, through “Sign in with Google” (the scopes openid, email and profile). Nothing else of your Google account is read, and Sapoche never sees your password."],
      },
      {
        h: "What the server keeps",
        p: [
          "An identifier made from your Google account id with a secret, so that it cannot be turned back into your account. Not your name, your email address or your picture: those stay on your own device, to be shown to you.",
          "A number that counts the times you signed out of every device, and, if you let the server keep it, the key to your library, stored encrypted with a secret of the server.",
          "Sessions (the proof that a device is signed in) are signed strings and are not stored by the server. The server logs that a call was made and whether it worked, never a session, a token, an email address or a name.",
        ],
      },
      {
        h: "Your library and the key",
        p: [
          "Your liked songs, playlists, history and listening statistics (for the yearly Recap) are kept on your devices. If you turn sync on, they are also kept on the server as an encrypted copy that your devices make and open with a key.",
          "By default, once you sign in, the server keeps that key for you so that a new device only needs you to sign in. This means whoever runs the server could read your library. You can turn it off in Settings, Account: then only you hold the key, as a recovery code, and the server cannot read your library.",
        ],
      },
      {
        h: "Genres and countries of artists (MusicBrainz)",
        p: [
          "For your Recap, the app can ask MusicBrainz (musicbrainz.org), an open music database, for the genres and the country of the artists you hear most. Only the artist names are sent, from your device to MusicBrainz. Sapoche's server is not involved and sees nothing of it.",
          "It is on by default and you can turn it off in Settings (Look up genres and countries): then nothing is sent. The answers are kept on your device only, and deleting your listening statistics deletes them.",
        ],
      },
      {
        h: "Listening brought in from ListenBrainz",
        p: [
          "If you choose to bring in your earlier listening (Recap, All time), the app asks ListenBrainz (listenbrainz.org), from your device, for the public listens of the username you type. Only that username is sent. Sapoche's server is not involved and sees nothing of it.",
          "What comes back is summed up by year and kept on your device only, and you can delete it in the Recap (Earlier listening, Delete what was brought in).",
        ],
      },
      {
        h: "Importing playlists from Spotify",
        p: [
          "When you paste a public Spotify link to import a playlist, the phone app reads Spotify's public embed page directly; the web app asks Spotify through Sapoche's server (because browsers block direct reads). The server only forwards the request and stores nothing.",
        ],
      },
      {
        h: "Rooms",
        p: [
          LOGIN,
          "The room does not keep your account: a member is shown by a name you chose and a code made from your device.",
          "An invitation link lets whoever has it into the room, and usually carries the key to the group's server too. Send it only to people you trust.",
          `The messages of a room's chat are kept on the server for ${CHAT_KEEP_DAYS} days, and no more than the last ${CHAT_KEEP_MAX.toLocaleString("en")}, so that people who come back can read them. The owner of the room can turn on end-to-end encryption: then the server cannot read the messages and pictures of the chat. The room's name, its queue and profile pictures are not encrypted.`,
        ],
      },
      {
        h: "Your control",
        p: [
          "Sign out: your library stays on your device and nothing is deleted on the server.",
          "Sign out of all devices: every other device is signed out, the library gets a new key and the old copy is deleted from the server.",
          "Delete my data on the server (Settings, Account): the account, the key, the synced library and the link between your devices are deleted from the server, and you are signed out. Your library stays on your device.",
        ],
      },
      {
        h: "Sharing",
        p: ["Sapoche does not sell or share this data, and shows no ads. It runs on Cloudflare, which carries the traffic and stores the data above for the server."],
      },
      {
        h: "Contact",
        p: ["Questions, or a request to delete data you can no longer reach from the app: open an issue at github.com/tranviethungpv/Sapoche."],
      },
    ],
  },
  vi: {
    title: "Sapoche: quyền riêng tư",
    heading: "Quyền riêng tư",
    updated: "Cập nhật ngày 26 tháng 12 năm 2026",
    intro: "Sapoche là app nhỏ để cùng bạn bè nghe nhạc. Bạn dùng được mà không cần tài khoản. Trang này nói điều gì xảy ra khi bạn đăng nhập bằng Google.",
    sections: [
      {
        h: "Sapoche xin Google gì",
        p: ["Chỉ để bạn chứng minh mình là ai: mã tài khoản Google, tên, địa chỉ email và ảnh của bạn, qua “Đăng nhập bằng Google” (các quyền openid, email và profile). Không đọc gì khác của tài khoản Google, và Sapoche không bao giờ thấy mật khẩu của bạn."],
      },
      {
        h: "Máy chủ giữ gì",
        p: [
          "Một mã định danh làm từ mã tài khoản Google của bạn bằng một bí mật, nên không thể đổi ngược ra tài khoản của bạn. Không giữ tên, email hay ảnh của bạn: chúng chỉ nằm trên máy của bạn để hiện cho bạn.",
          "Một con số đếm số lần bạn đăng xuất mọi máy, và, nếu bạn để máy chủ giữ, khoá của thư viện, cất đã mã hoá bằng một bí mật của máy chủ.",
          "Phiên (bằng chứng một máy đã đăng nhập) là chuỗi có chữ ký và máy chủ không lưu. Nhật ký của máy chủ chỉ ghi một lệnh đã gọi và có chạy được không, không bao giờ ghi phiên, mã, email hay tên.",
        ],
      },
      {
        h: "Thư viện và khoá",
        p: [
          "Bài đã thích, danh sách phát, lịch sử và thống kê nghe (cho Recap cuối năm) nằm trên máy của bạn. Nếu bật đồng bộ, chúng còn nằm trên máy chủ dưới dạng bản mã hoá mà các máy của bạn tự tạo và mở bằng một khoá.",
          "Mặc định, sau khi đăng nhập, máy chủ giữ khoá đó giúp bạn để máy mới chỉ cần đăng nhập. Nghĩa là người vận hành máy chủ có thể đọc thư viện của bạn. Bạn tắt được ở Cài đặt, Tài khoản: khi đó chỉ bạn giữ khoá, dưới dạng mã khôi phục, và máy chủ không đọc được thư viện.",
        ],
      },
      {
        h: "Thể loại và quốc gia của nghệ sĩ (MusicBrainz)",
        p: [
          "Cho Recap của bạn, app có thể hỏi MusicBrainz (musicbrainz.org), một cơ sở dữ liệu nhạc mở, thể loại và quốc gia của các nghệ sĩ bạn nghe nhiều nhất. Chỉ tên nghệ sĩ được gửi, từ máy của bạn tới MusicBrainz. Máy chủ của Sapoche không tham gia và không thấy gì về việc này.",
          "Mặc định là bật, bạn tắt được ở Cài đặt (Tra thể loại và quốc gia): khi đó không gửi gì. Câu trả lời chỉ được giữ trên máy của bạn, và xoá thống kê nghe là xoá luôn chúng.",
        ],
      },
      {
        h: "Lịch sử nghe đưa vào từ ListenBrainz",
        p: [
          "Nếu bạn chọn đưa lịch sử nghe từ trước vào (Recap, Mọi lúc), app hỏi ListenBrainz (listenbrainz.org), từ máy của bạn, các lượt nghe công khai của tên người dùng bạn nhập. Chỉ tên đó được gửi. Máy chủ của Sapoche không tham gia và không thấy gì về việc này.",
          "Những gì nhận về được cộng theo năm và chỉ giữ trên máy của bạn; bạn xoá được trong Recap (Nghe từ trước, Xoá những gì đã đưa vào).",
        ],
      },
      {
        h: "Nhập danh sách phát từ Spotify",
        p: [
          "Khi bạn dán đường dẫn Spotify công khai để nhập danh sách phát, app trên điện thoại đọc thẳng trang nhúng công khai của Spotify; bản web nhờ máy chủ Sapoche đọc hộ (do trình duyệt chặn đọc thẳng). Máy chủ chỉ chuyển tiếp yêu cầu và không lưu gì.",
        ],
      },
      {
        h: "Phòng",
        p: [
          LOGIN,
          "Phòng không lưu tài khoản của bạn: một thành viên hiện bằng tên bạn chọn và một mã làm từ máy của bạn.",
          "Ai có liên kết mời đều vào được phòng, và liên kết thường mang theo cả khoá của máy chủ nhóm. Chỉ gửi cho người bạn tin.",
          `Tin nhắn trong chat của phòng được giữ trên máy chủ ${CHAT_KEEP_DAYS} ngày, và không quá ${CHAT_KEEP_MAX.toLocaleString("vi")} tin gần nhất, để người quay lại còn đọc được. Chủ phòng có thể bật mã hoá đầu cuối: khi đó máy chủ không đọc được tin nhắn và ảnh trong chat. Tên phòng, hàng đợi và ảnh đại diện không được mã hoá.`,
        ],
      },
      {
        h: "Bạn quyết định",
        p: [
          "Đăng xuất: thư viện vẫn ở trên máy và không có gì bị xoá trên máy chủ.",
          "Đăng xuất mọi máy: mọi máy khác bị đăng xuất, thư viện có khoá mới và bản cũ bị xoá khỏi máy chủ.",
          "Xoá dữ liệu của tôi trên máy chủ (Cài đặt, Tài khoản): tài khoản, khoá, thư viện đã đồng bộ và liên kết giữa các máy của bạn bị xoá khỏi máy chủ, và bạn bị đăng xuất. Thư viện vẫn ở trên máy của bạn.",
        ],
      },
      {
        h: "Chia sẻ",
        p: ["Sapoche không bán hay chia sẻ dữ liệu này, và không có quảng cáo. App chạy trên Cloudflare, nơi chuyển lưu lượng và lưu những dữ liệu nói trên cho máy chủ."],
      },
      {
        h: "Liên hệ",
        p: ["Câu hỏi, hoặc yêu cầu xoá dữ liệu mà bạn không còn vào được từ app: mở một issue tại github.com/tranviethungpv/Sapoche."],
      },
    ],
  },
};

const escape = (text: string) => text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);

export function privacyPage(language: Language, loginRequired: boolean): string {
  const t = TEXTS[language];
  const login = ROOM_LOGIN[language][loginRequired ? "needed" : "free"];
  const body = t.sections.map((s) => `<h2>${escape(s.h)}</h2>${s.p.map((p) => `<p>${escape(p === LOGIN ? login : p)}</p>`).join("")}`).join("");
  return `<!doctype html><html lang="${language}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escape(t.title)}</title><style>
:root{color-scheme:light dark;--bg:#fff7f9;--fg:#2a1b25;--muted:#6b5660}
@media(prefers-color-scheme:dark){:root{--bg:#170d14;--fg:#f7eaf1;--muted:#b9a3b0}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.6 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:42rem;margin:0 auto;padding:2rem 1.25rem 4rem}h1{font-size:1.8rem;margin:0 0 .25rem}h2{font-size:1.15rem;margin:2rem 0 .25rem}p{margin:.5rem 0}.muted{color:var(--muted)}
</style></head><body><main><h1>${escape(t.heading)}</h1><p class="muted">${escape(t.updated)}</p><p>${escape(t.intro)}</p>${body}</main></body></html>`;
}
