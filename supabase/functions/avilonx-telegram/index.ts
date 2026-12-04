// AvilonX Clocking: Telegram bot (Supabase Edge Function). Members clock by
// sending the sticker's scratch code; loft reader owners also get results.
//
// Deploy as "avilonx-telegram" with JWT verification OFF (Telegram cannot send
// a Supabase login). Secrets (Edge Functions → Secrets):
//   TELEGRAM_BOT_TOKEN       from @BotFather
//   AVILONX_TELEGRAM_SECRET  shown on Super Admin → Telegram bot
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
//
// It answers three kinds of request:
//   GET  ?setup=<secret>        connects the bot to this function (once)
//   POST from Telegram          /start <code> connects a member, /stop disconnects,
//                               any other text is a scratch code to clock (chat-clock.sql)
//   POST from the database      { outbox_id } sends that message
const TOKEN = Deno.env.get("TELEGRAM_BOT_TOKEN") ?? "";
const SECRET = Deno.env.get("AVILONX_TELEGRAM_SECRET") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const reply = (body: unknown, status = 200) =>
  new Response(typeof body === "string" ? body : JSON.stringify(body), { status, headers: { "Content-Type": typeof body === "string" ? "text/plain" : "application/json" } });

async function rpc(name: string, args: Record<string, unknown>) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  if (!response.ok) throw new Error(`${name}: ${response.status} ${await response.text()}`);
  return response.status === 204 ? null : response.json();
}

// "01:30:55" from seconds; PH clock time from a UTC time stored without a zone.
const two = (n: number) => String(n).padStart(2, "0");
const flight = (s: unknown) => { const t = Math.round(Number(s)); return Number.isFinite(t) && t >= 0 ? `${two(Math.floor(t / 3600))}:${two(Math.floor(t % 3600 / 60))}:${two(t % 60)}` : ""; };
const phTime = (value: unknown) => {
  if (!value) return "";
  const text = String(value).replace(" ", "T"), at = new Date(/[zZ]|[+-]\d\d:?\d\d$/.test(text) ? text : `${text}Z`);
  return Number.isNaN(at.getTime()) ? "" : at.toLocaleTimeString("en-PH", { timeZone: "Asia/Manila", hour: "numeric", minute: "2-digit", second: "2-digit" });
};
const HELP = "Send the scratch code of the arriving pigeon's sticker (for example A7K2Q9) to clock it. The arrival time is when AvilonX receives your message.\n\n/stop disconnects this chat.";

// The answer to a scratch code: clocked, already clocked, or why not.
function clockReply(r: Record<string, unknown>): string {
  if (r.status === "not_linked") return "This chat is not connected to AvilonX. Open AvilonX → Settings → Telegram and press Connect Telegram.";
  // One sticker in several clubs (sticker-many-clubs.sql): one line per club, the time once.
  const many = Array.isArray(r.results) ? r.results as Record<string, unknown>[] : [];
  if (many.length > 1) {
    const lines = [`Pigeon ${r.pigeon_ring} ${r.status === "accepted" ? "clocked" : "already clocked"} at ${phTime(r.received_at_utc)} (PH)`, ""];
    for (const x of many) {
      const name = `${x.club_name} · ${x.race}`;
      if (x.status === "accepted") {
        const detail = [flight(x.flight_seconds) && `Flying ${flight(x.flight_seconds)}`, x.speed_m_per_min != null && `${Number(x.speed_m_per_min).toLocaleString("en-PH", { maximumFractionDigits: 3 })} m/min`].filter(Boolean).join(" · ");
        lines.push(`✓ ${name}${detail ? `\n   ${detail}` : ""}`);
      } else if (x.status === "duplicate") lines.push(`– ${name} · Already clocked ${phTime(x.received_at_utc)}`);
      else lines.push(`✗ ${name}\n   ${x.message ?? "Not clocked."}`);
    }
    if (r.status === "accepted") lines.push("", "Provisional until each club verifies it. Bring the pigeon for Show up.");
    return lines.join("\n");
  }
  if (r.status === "accepted" || r.status === "duplicate") {
    const lines = [
      r.status === "accepted" ? `✓ Clocked: ${r.pigeon_ring}` : `Already clocked: ${r.pigeon_ring}`,
      `${r.race}${r.club_name ? ` (${r.club_name})` : ""}`,
      `Arrival: ${phTime(r.received_at_utc)} (PH)`,
    ];
    if (flight(r.flight_seconds)) lines.push(`Flying time: ${flight(r.flight_seconds)}`);
    if (r.speed_m_per_min != null) lines.push(`Speed: ${Number(r.speed_m_per_min).toLocaleString("en-PH", { maximumFractionDigits: 3 })} m/min`);
    lines.push(r.status === "accepted" ? "Provisional until the club verifies it. Bring the pigeon for Show up." : "This pigeon already had a receipt.");
    return lines.join("\n");
  }
  return `✗ Not clocked\n${r.message ?? "This code could not be clocked."}`;
}

async function telegram(method: string, body: Record<string, unknown>) {
  const response = await fetch(`https://api.telegram.org/bot${TOKEN}/${method}`, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body),
  });
  return response.json();
}

Deno.serve(async (request) => {
  if (!TOKEN || !SECRET) return reply("Set TELEGRAM_BOT_TOKEN and AVILONX_TELEGRAM_SECRET in Edge Functions → Secrets.", 500);
  const url = new URL(request.url);

  // Once, from the Super Admin's link: tell Telegram to send messages here.
  if (request.method === "GET") {
    if (url.searchParams.get("setup") !== SECRET) return reply("AvilonX Telegram bot is running.");
    const here = `${url.origin}${url.pathname}`;
    const result = await telegram("setWebhook", { url: here, secret_token: SECRET, allowed_updates: ["message"] });
    return reply(result.ok ? "Connected: members can now connect and clock by sending scratch codes. You can close this page." : `Telegram said: ${result.description}`, result.ok ? 200 : 400);
  }
  if (request.method !== "POST") return reply("Method not allowed", 405);

  // From Telegram (it sends the secret in this header).
  const telegramSecret = request.headers.get("x-telegram-bot-api-secret-token");
  if (telegramSecret !== null) {
    if (telegramSecret !== SECRET) return reply("Forbidden", 403);
    const update = await request.json();
    const message = update?.message;
    const chatId = message?.chat?.id;
    const text = String(message?.text ?? "").trim();
    if (!chatId) return reply({ ok: true });
    try {
      if (text.startsWith("/start")) {
        const code = text.split(/\s+/)[1] ?? "";
        const linked = code ? await rpc("telegram_link_by_code", { p_code: code, p_chat_id: chatId }) : null;
        await telegram("sendMessage", {
          chat_id: chatId,
          text: linked?.ok
            ? `Connected: ${linked.member}\n\n${HELP}`
            : "To connect, open AvilonX → Settings → Telegram and press Connect Telegram (the link works for 30 minutes).",
        });
      } else if (text.startsWith("/stop")) {
        const count = await rpc("telegram_unlink_chat", { p_chat_id: chatId });
        await telegram("sendMessage", { chat_id: chatId, text: count ? "Stopped: no more AvilonX messages here. Connect again from AvilonX → Settings." : "This chat is not connected to AvilonX." });
      } else if (text.startsWith("/") || !text) {
        await telegram("sendMessage", { chat_id: chatId, text: HELP });
      } else if (text.length > 60 || /\s.*\s/.test(text)) {
        await telegram("sendMessage", { chat_id: chatId, text: `That does not look like a scratch code.\n\n${HELP}` });
      } else {
        // A scratch code: clock it now (the server time is the arrival time).
        const sentAt = message?.date ? new Date(Number(message.date) * 1000).toISOString() : null;
        const result = await rpc("telegram_sticker_clock", { p_chat_id: chatId, p_code: text, p_sent_at: sentAt });
        await telegram("sendMessage", { chat_id: chatId, text: clockReply(result ?? {}), reply_to_message_id: message.message_id });
      }
    } catch (error) {
      console.error(error);
    }
    return reply({ ok: true });
  }

  // From the database: send one queued message.
  if (request.headers.get("authorization") !== `Bearer ${SECRET}`) return reply("Forbidden", 403);
  const { outbox_id } = await request.json().catch(() => ({}));
  if (!outbox_id) return reply("outbox_id missing", 400);
  const queued = await rpc("telegram_take_message", { p_id: outbox_id });
  if (!queued?.chat_id) return reply({ ok: true, skipped: true });
  const sent = await telegram("sendMessage", { chat_id: queued.chat_id, text: queued.text });
  await rpc("telegram_mark_sent", { p_id: outbox_id, p_error: sent.ok ? null : String(sent.description ?? "Telegram refused the message") });
  return reply({ ok: Boolean(sent.ok) });
});
