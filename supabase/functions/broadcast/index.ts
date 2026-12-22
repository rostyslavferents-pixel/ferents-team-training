// Ferents Team Training — серверна розсилка (Web Push + Telegram) від імені сенсея.
// Викликається з бази (pg_net) з ключем x-cron-key із таблиці private_keys — так само, як «reminders».
// Verify JWT: вимкнено. Тіло: { audience, section, group, title, body, url } — кому саме, рахує база (push_targets / telegram_targets).
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (d: unknown, s = 200) => new Response(JSON.stringify(d), { status: s, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: k } = await db.from("private_keys").select("v").eq("k", "cron").maybeSingle();
  if (!k?.v || req.headers.get("x-cron-key") !== k.v) return json({ error: "forbidden" }, 403);

  const b = await req.json().catch(() => ({}));
  const { data: coach } = await db.from("coaches").select("email").limit(1).maybeSingle();
  const args = {
    p_kind: "announcement",
    p_audience: b.audience ?? "all",
    p_section: b.section || null,
    p_group: b.group || null,
    p_exclude: String(coach?.email ?? ""),
  };

  // Web Push
  let sent = 0, pushError = "";
  try {
    const { data: targets, error } = await db.rpc("push_targets", args);
    if (error) throw new Error(error.message);
    const pub = Deno.env.get("VAPID_PUBLIC_KEY"), priv = Deno.env.get("VAPID_PRIVATE_KEY");
    if (!pub || !priv) throw new Error("no_vapid_keys");
    webpush.setVapidDetails(Deno.env.get("VAPID_SUBJECT") ?? "mailto:rostyslavferents@gmail.com", pub, priv);
    const payload = JSON.stringify({ title: String(b.title || "Ferents Team").slice(0, 80), body: String(b.body || "").slice(0, 240), url: String(b.url || "./"), tag: "announcement" });
    const gone: string[] = [];
    await Promise.all((targets ?? []).map(async (t: { endpoint: string; sub: webpush.PushSubscription }) => {
      try { await webpush.sendNotification(t.sub, payload, { TTL: 86400 }); sent++; }
      catch (e) { const s = (e as { statusCode?: number }).statusCode; if (s === 404 || s === 410) gone.push(t.endpoint); }
    }));
    if (gone.length) await db.from("push_subscriptions").delete().in("endpoint", gone);
  } catch (e) { pushError = String((e as Error)?.message || e); }

  // Telegram
  let tgSent = 0, tgTargets = 0, tgError = "";
  const token = Deno.env.get("TELEGRAM_BOT_TOKEN");
  if (!token) tgError = "no_bot_token";
  else {
    const { data: chats, error } = await db.rpc("telegram_targets", args);
    if (error) tgError = error.message;
    tgTargets = chats?.length ?? 0;
    const { data: cfg } = await db.from("team_settings").select("value").eq("key", "telegram").maybeSingle();
    const app = String((cfg?.value as { app?: string } | null)?.app || "");
    const link = app ? new URL(String(b.url || "./"), app).href : "";
    const e = (s: string) => s.replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c]!));
    const text = `<b>${e(String(b.title || "Ferents Team").slice(0, 120))}</b>` + (b.body ? `\n\n${e(String(b.body).slice(0, 1000))}` : "");
    const blocked: number[] = [];
    for (const c of (chats ?? []) as { chat_id: number }[]) {
      const r = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          chat_id: c.chat_id, text, parse_mode: "HTML", disable_web_page_preview: true,
          ...(link.startsWith("https://") ? { reply_markup: { inline_keyboard: [[{ text: "Відкрити застосунок", url: link }]] } } : {}),
        }),
      }).then((x) => x.json()).catch(() => null);
      if (r?.ok) tgSent++;
      else {
        tgError = String(r?.description || "send_failed");
        if (r?.error_code === 403 || r?.error_code === 400 && /chat not found/i.test(r?.description || "")) blocked.push(c.chat_id);
      }
      await new Promise((res) => setTimeout(res, 40));
    }
    if (blocked.length) await db.from("telegram_links").delete().in("chat_id", blocked);
  }
  return json({ section: b.section, group: b.group, sent, push_error: pushError || undefined, telegram: tgSent, telegram_targets: tgTargets, telegram_error: tgError || undefined });
});
