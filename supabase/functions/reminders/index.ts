// Ferents Team Training — нагадування спортсменам старшої групи в Telegram.
// Запускається щогодини (pg_cron). Секрет: TELEGRAM_BOT_TOKEN. Verify JWT: вимкнено —
// натомість ключ x-cron-key звіряється з таблицею private_keys (її бачить лише сервер).
// Що надсилає (за київським часом):
//   • зранку (за замовчуванням о 8:00) — відмітити «Готовність» + норма води на день (лише тим, хто ще не відмітився);
//   • за 2 год до тренування групи — перекус і вода з собою;
//   • після тренування — поїсти протягом години, вода, вчасно спати;
//   • о 13:00 — нагадування про воду.
//   • у день змагань о 7:00 — побажання успіху учасникам події та їхнім батькам (окремо від налаштувань нагадувань).
// Тренер вмикає/вимикає види нагадувань у застосунку: Налаштування → Нагадування спортсменам.
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (d: unknown, s = 200) => new Response(JSON.stringify(d), { status: s, headers: { "Content-Type": "application/json" } });

function kyivNow() {
  const p = Object.fromEntries(new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Kyiv", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", hour12: false, weekday: "short",
  }).formatToParts(new Date()).map((x) => [x.type, x.value]));
  const wd = ({ Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 } as Record<string, number>)[p.weekday];
  return { day: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour) % 24, wd };
}
const hourOf = (t: string | null) => (t ? Number(String(t).slice(0, 2)) : null);
// Кінець тренування округлюємо вгору: 19:30 → о 20:00 (щоб повідомлення прийшло вже після)
const hourUp = (t: string | null) => (t ? Number(String(t).slice(0, 2)) + (Number(String(t).slice(3, 5)) > 0 ? 1 : 0) : null);
const firstName = (n: string) => String(n || "").trim().split(/\s+/)[1] || String(n || "").trim().split(/\s+/)[0] || "";
const liters = (ml: number) => (Math.round(ml / 100) / 10).toLocaleString("uk-UA");

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: k } = await db.from("private_keys").select("v").eq("k", "cron").maybeSingle();
  if (!k?.v || req.headers.get("x-cron-key") !== k.v) return json({ error: "forbidden" }, 403);
  const token = Deno.env.get("TELEGRAM_BOT_TOKEN");
  if (!token) return json({ error: "no_bot_token" }, 500);

  const body = await req.json().catch(() => ({}));
  const now = kyivNow();
  const hour = typeof body.hour === "number" ? body.hour : now.hour; // для перевірки вручну

  // День змагань: о 7:00 — побажання успіху учасникам і їхнім батькам (лише в день події)
  let wishes = 0;
  if (hour === 7) {
    const { data: tgRow0 } = await db.from("team_settings").select("value").eq("key", "telegram").maybeSingle();
    const app0 = String((tgRow0?.value as { app?: string } | null)?.app || "");
    // Подія може тривати кілька днів: вітаємо в день виступу спортсмена (якщо вказано), інакше — в перший день
    const { data: evs } = await db.from("events").select("id, title, place, participants, date, trip").contains("dates", [now.day]);
    for (const ev of (evs ?? []) as any[]) {
      const fdate = (ev.trip && typeof ev.trip === "object" && ev.trip.fdate) || {};
      const ids = (Array.isArray(ev.participants) ? ev.participants : []).map(String)
        .filter((id: string) => (fdate[id] || ev.date) === now.day);
      if (!ids.length) continue;
      const [{ data: kids }, { data: links }] = await Promise.all([
        db.from("athletes").select("id, full_name").in("id", ids),
        db.from("member_athletes").select("email, athlete_id").in("athlete_id", ids),
      ]);
      const emails = [...new Set((links ?? []).map((l: any) => String(l.email).toLowerCase()))];
      if (!emails.length) continue;
      const [{ data: mem }, { data: tl }] = await Promise.all([
        db.from("members").select("email, role").in("email", emails),
        db.from("telegram_links").select("chat_id, email").in("email", emails),
      ]);
      const nameOf = new Map((kids ?? []).map((a: any) => [String(a.id), firstName(a.full_name)]));
      const roleOf = new Map((mem ?? []).map((m: any) => [String(m.email).toLowerCase(), m.role]));
      const where = ev.place ? ` (${String(ev.place).trim()})` : "";
      // Один чат — одне повідомлення, навіть якщо в ньому кілька дітей
      const byChat = new Map<number, { parent: boolean; names: Set<string> }>();
      for (const t of (tl ?? []) as any[]) {
        const e = String(t.email).toLowerCase(), chat = Number(t.chat_id);
        const role = roleOf.get(e);
        if (role !== "parent" && role !== "athlete") continue;
        const cur = byChat.get(chat) ?? { parent: false, names: new Set<string>() };
        if (role === "parent") cur.parent = true;
        for (const l of (links ?? []) as any[]) if (String(l.email).toLowerCase() === e) cur.names.add(nameOf.get(String(l.athlete_id)) || "");
        byChat.set(chat, cur);
      }
      for (const [chat, w] of byChat) {
        const names = [...w.names].filter(Boolean);
        const text = w.parent
          ? `🥋 Сьогодні день змагань — ${ev.title}${where}!\n${names.length ? names.join(", ") + (names.length > 1 ? " виступають" : " виступає") + " сьогодні. " : ""}Сенсей і вся команда вболівають і бажають успіху! 💪🇺🇦`
          : `🥋 Сьогодні бій${names[0] ? ", " + names[0] : ""}! ${ev.title}${where}.\nСенсей і вся команда вболівають за тебе. Сили, швидкості та перемог! 💪🇺🇦`;
        const { error: dup } = await db.from("reminder_log").insert({ chat_id: chat, kind: "event-" + ev.id, day: now.day });
        if (dup) continue;
        const r = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ chat_id: chat, text, ...(app0.startsWith("https://") ? { reply_markup: { inline_keyboard: [[{ text: "Відкрити застосунок", url: app0 }]] } } : {}) }),
        }).then((x) => x.json()).catch(() => null);
        if (r?.ok) wishes++;
        await new Promise((res) => setTimeout(res, 40));
      }
    }
  }

  const { data: cfgRow } = await db.from("team_settings").select("value").eq("key", "reminders").maybeSingle();
  const cfg = { enabled: true, morning: true, training: true, water: true, morning_hour: 8, ...(cfgRow?.value ?? {}) } as Record<string, any>;
  if (!cfg.enabled) return json({ skipped: "disabled", wishes });
  const { data: tgRow } = await db.from("team_settings").select("value").eq("key", "telegram").maybeSingle();
  const app = String((tgRow?.value as { app?: string } | null)?.app || "");

  const { data: targets, error } = await db.rpc("reminder_targets", { p_day: now.day });
  if (error) return json({ error: error.message }, 500);
  const { data: sched } = await db.from("schedule").select("weekday, group_name, section, start_time, end_time").eq("group_name", "Старша");
  // Канікулярний розклад: у дні періоду замінює звичайний розклад секції
  const { data: periods } = await db.from("schedule_periods").select("section, date_from, date_to, days, slots, off_dates")
    .not("published_at", "is", null).lte("date_from", now.day).gte("date_to", now.day);
  const holSecs = new Set((periods ?? []).map((p: any) => p.section));
  const today = (sched ?? []).filter((s: any) => Number(s.weekday) === now.wd && !(s.section && holSecs.has(s.section)));
  for (const p of (periods ?? []) as any[]) {
    if ((p.off_dates ?? []).includes(now.day) || !(p.days ?? []).map(Number).includes(now.wd)) continue;
    for (const x of (p.slots ?? []) as any[]) if (x.group_name === "Старша")
      today.push({ weekday: now.wd, group_name: x.group_name, section: p.section, start_time: x.start_time, end_time: x.end_time ?? null });
  }

  let sent = 0;
  const send = async (chat: number, kind: string, text: string) => {
    const { error: dup } = await db.from("reminder_log").insert({ chat_id: chat, kind, day: now.day });
    if (dup) return; // уже надсилали сьогодні
    const r = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ chat_id: chat, text, ...(app.startsWith("https://") ? { reply_markup: { inline_keyboard: [[{ text: "Відкрити застосунок", url: app }]] } } : {}) }),
    }).then((x) => x.json()).catch(() => null);
    if (r?.ok) sent++;
    else if (r?.error_code === 403) await db.from("telegram_links").delete().eq("chat_id", chat); // заблокував бота
    await new Promise((res) => setTimeout(res, 40));
  };

  for (const t of (targets ?? []) as any[]) {
    const mySessions = today.filter((s: any) => !s.section || !t.section || s.section === t.section);
    const trainDay = mySessions.length > 0;
    const w = Number(t.weight) || 0;
    const water = w ? w * 35 + (trainDay ? 750 : 0) : (trainDay ? 2500 : 2000);
    const name = firstName(t.full_name);

    if (cfg.morning && hour === Number(cfg.morning_hour) && !t.checked)
      await send(t.chat_id, "morning", `Доброго ранку${name ? ", " + name : ""}! ☀️\nВідміть у застосунку, як ти сьогодні — сон і самопочуття, 10 секунд.\n💧 Твоя норма води сьогодні — близько ${liters(water)} л.`);

    if (cfg.training) for (const s of mySessions) {
      const st = hourOf(s.start_time), en = hourUp(s.end_time) ?? (st !== null ? st + 2 : null);
      if (st !== null && hour === st - 2)
        await send(t.chat_id, "pre-" + st, `Через 2 години тренування (${String(s.start_time).slice(0, 5)}). 🥋\n🍌 Час легкого перекусу: банан, бутерброд з медом або йогурт.\n💧 Візьми з собою пляшку води 0,5–0,75 л.`);
      if (en !== null && hour === en)
        await send(t.chat_id, "post-" + en, `Гарне тренування! 💪\n🍽 Протягом години поїж: сир або кефір з бананом, або ${en <= 16 ? "повноцінний обід" : "повноцінна вечеря"}.\n💧 Попий води.\n😴 І лягай вчасно — сон відновлює найкраще.`);
    }

    if (cfg.water && hour === 13)
      await send(t.chat_id, "water", `💧 Нагадування про воду: випий склянку зараз.\nСьогодні твоя норма — близько ${liters(water)} л${trainDay ? " — сьогодні ще й тренування" : ""}.`);
  }
  return json({ hour, day: now.day, targets: (targets ?? []).length, sent, wishes });
});
