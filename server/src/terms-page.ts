import type { pageLanguage } from "./join-page";

type Language = ReturnType<typeof pageLanguage>;

/** The terms of use that Google's consent screen links to: plain words for a small project made for a group of friends. */
const TEXTS = {
  en: {
    title: "Sapoche: terms of use",
    heading: "Terms of use",
    updated: "Updated 1 December 2026",
    intro: "Sapoche is a small free app for listening to music together with friends. By using it you agree to these few terms.",
    sections: [
      {
        h: "What Sapoche is",
        p: [
          "A personal project, offered free and as it is, with no promise that it will always work, stay the same or exist. It may change or stop at any time.",
          "Sapoche does not host music. Each device plays songs from YouTube itself, and YouTube’s own terms apply to that. Sapoche is not made by, or connected to, YouTube or Google.",
        ],
      },
      {
        h: "Your account",
        p: [
          "Signing in with Google is optional. You are responsible for your own devices and Google account. Anything done while a device of yours is signed in counts as done by you.",
          "You can sign out of every device, or delete your Sapoche account, at any time in Settings, Account. What is kept about you is described in the privacy policy.",
        ],
      },
      {
        h: "Using rooms and chat",
        p: ["What you send in a room (messages, pictures, stickers) is your responsibility. Do not send anything illegal, hateful or harmful, and do not use Sapoche to overload or attack its server. Access may be limited or removed for those who do."],
      },
      {
        h: "No warranty",
        p: ["Sapoche is provided without any warranty. To the extent the law allows, its maker is not liable for loss of data, music or time that comes from using it. Keep a backup of anything you care about (Settings, Backup)."],
      },
      {
        h: "Changes and contact",
        p: ["These terms may change; the date above says when. Using Sapoche after a change means you accept it. Questions: open an issue at github.com/tranviethungpv/Sapoche."],
      },
    ],
  },
  vi: {
    title: "Sapoche: điều khoản sử dụng",
    heading: "Điều khoản sử dụng",
    updated: "Cập nhật ngày 1 tháng 12 năm 2026",
    intro: "Sapoche là app nhỏ, miễn phí, để cùng bạn bè nghe nhạc. Khi dùng, bạn đồng ý với vài điều khoản ngắn dưới đây.",
    sections: [
      {
        h: "Sapoche là gì",
        p: [
          "Một dự án cá nhân, cho dùng miễn phí và nguyên trạng, không hứa lúc nào cũng chạy, giữ nguyên hay còn tồn tại. Nó có thể đổi hoặc dừng bất cứ lúc nào.",
          "Sapoche không lưu nhạc. Mỗi máy tự phát bài từ YouTube, và điều khoản của YouTube áp dụng cho phần đó. Sapoche không do YouTube hay Google làm ra và không liên kết với họ.",
        ],
      },
      {
        h: "Tài khoản của bạn",
        p: [
          "Đăng nhập bằng Google là tuỳ chọn. Bạn chịu trách nhiệm về máy và tài khoản Google của mình. Việc làm khi một máy của bạn đang đăng nhập được coi là do bạn làm.",
          "Bạn đăng xuất khỏi mọi máy, hay xoá tài khoản Sapoche, lúc nào cũng được ở Cài đặt, Tài khoản. Điều gì được giữ về bạn nằm ở chính sách riêng tư.",
        ],
      },
      {
        h: "Dùng phòng và trò chuyện",
        p: ["Những gì bạn gửi trong phòng (tin nhắn, ảnh, nhãn dán) là trách nhiệm của bạn. Đừng gửi điều trái pháp luật, thù ghét hay có hại, và đừng dùng Sapoche để làm quá tải hay tấn công máy chủ của nó. Ai làm vậy có thể bị hạn chế hoặc bị gỡ quyền dùng."],
      },
      {
        h: "Không bảo đảm",
        p: ["Sapoche được cung cấp không kèm bảo đảm nào. Trong phạm vi luật cho phép, người làm ra nó không chịu trách nhiệm về mất dữ liệu, nhạc hay thời gian do dùng nó. Hãy giữ bản sao lưu những gì bạn quan tâm (Cài đặt, Sao lưu)."],
      },
      {
        h: "Thay đổi và liên hệ",
        p: ["Các điều khoản này có thể đổi; ngày ở trên cho biết lúc nào. Dùng Sapoche sau khi đổi nghĩa là bạn chấp nhận. Câu hỏi: mở một issue tại github.com/tranviethungpv/Sapoche."],
      },
    ],
  },
};

const escape = (text: string) => text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);

export function termsPage(language: Language): string {
  const t = TEXTS[language];
  const body = t.sections.map((s) => `<h2>${escape(s.h)}</h2>${s.p.map((p) => `<p>${escape(p)}</p>`).join("")}`).join("");
  return `<!doctype html><html lang="${language}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escape(t.title)}</title><style>
:root{color-scheme:light dark;--bg:#fff7f9;--fg:#2a1b25;--muted:#6b5660}
@media(prefers-color-scheme:dark){:root{--bg:#170d14;--fg:#f7eaf1;--muted:#b9a3b0}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.6 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:42rem;margin:0 auto;padding:2rem 1.25rem 4rem}h1{font-size:1.8rem;margin:0 0 .25rem}h2{font-size:1.15rem;margin:2rem 0 .25rem}p{margin:.5rem 0}.muted{color:var(--muted)}
</style></head><body><main><h1>${escape(t.heading)}</h1><p class="muted">${escape(t.updated)}</p><p>${escape(t.intro)}</p>${body}</main></body></html>`;
}
