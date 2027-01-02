// What people do with Poopalz, from totals that never say who.
//
//   node scripts/how-its-going.mjs [--days 14]
//
// Needs CLOUDFLARE_API_TOKEN with read access to the database. `--local <folder>` reads a database made by
// `wrangler dev --persist-to <folder>` instead. It compares the last so many days, today included, with as many before.
import { spawnSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const option = (name, otherwise) => {
  const at = process.argv.indexOf(`--${name}`);
  return at < 0 ? otherwise : process.argv[at + 1];
};
const days = Number(option("days", 14));
if (!Number.isInteger(days) || days < 1) throw new Error("--days takes a whole number of days.");
const local = option("local");
const back = (many) => new Date(Date.now() - many * 86_400_000).toISOString();
const [from, before] = [back(days - 1).slice(0, 10), back(2 * days - 1).slice(0, 10)];

const windows = `WITH spans(span, start, stop) AS (VALUES ('now', '${from}', '9999'), ('before', '${before}', '${from}'))`;
// How soon the first pal reacted, for poos somebody was told about at least a day ago.
const answers = `${windows}, first AS (
    SELECT s.span, (julianday((SELECT MIN(at) FROM reactions WHERE drop_id = d.id AND from_id <> d.from_id)) - julianday(COALESCE(d.first_at, d.at))) * 1440 AS minutes
    FROM drops d JOIN spans s ON COALESCE(d.first_at, d.at) >= s.start AND COALESCE(d.first_at, d.at) < s.stop
    WHERE d.earlier = 0 AND COALESCE(d.first_at, d.at) < '${back(1)}' AND EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id))
  SELECT span, CASE WHEN minutes IS NULL THEN 'never' WHEN minutes < 5 THEN 'under 5 min' WHEN minutes < 60 THEN 'under an hour'
    WHEN minutes < 1440 THEN 'under a day' ELSE 'later' END AS name, COUNT(*) AS count FROM first GROUP BY 1, 2`;
const people = `${windows}, each AS (
    SELECT s.span, d.from_id, COUNT(*) AS poos, julianday(MAX(d.at)) - julianday(MIN(d.at)) AS apart
    FROM drops d JOIN spans s ON d.at >= s.start AND d.at < s.stop GROUP BY 1, 2)
  SELECT span, 'people who sent one' AS name, COUNT(*) AS count FROM each GROUP BY 1
  UNION ALL SELECT span, 'and another over 20 hours later', SUM(apart * 24 > 20) FROM each GROUP BY 1
  UNION ALL SELECT span, 'poos', SUM(poos) FROM each GROUP BY 1`;
const counts = `${windows} SELECT s.span, e.name, SUM(e.count) AS count FROM event_counts e JOIN spans s ON e.day >= s.start AND e.day < s.stop GROUP BY 1, 2`;

function ask(sql) {
  const where = local ? ["--local", "--persist-to", path.resolve(local)] : ["--remote"];
  const ran = spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", ...where, "--json", "--command", sql], {
    cwd: fileURLToPath(new URL("../api", import.meta.url)), encoding: "utf8", env: { ...process.env, CI: "1" },
  });
  if (ran.status !== 0) throw new Error(`Couldn't read the database.\n${ran.stdout}${ran.stderr}`);
  const table = {};
  for (const { span, name, count } of JSON.parse(ran.stdout)[0].results) (table[name] ??= { now: 0, before: 0 })[span] = count;
  return table;
}

const counted = ask(counts);
const known = new Set();
const pick = (names) => Object.entries(names).map(([name, words]) => { known.add(name); return [words, counted[name]]; });
const lengths = (who) => ({ [`${who}_under_1_min`]: "under a minute", [`${who}_1_to_5_min`]: "1 to 5 minutes", [`${who}_5_to_15_min`]: "5 to 15 minutes", [`${who}_over_15_min`]: "longer" });
const show = (title, rows) => {
  console.log(`\n${title}`);
  for (const [words, one] of rows) console.log(`  ${words.padEnd(34)}${String(one?.now ?? 0).padStart(6)}${String(one?.before ?? 0).padStart(8)}`);
};
const all = (table, names) => names.map((name) => [name, table[name]]);

console.log(`${"".padEnd(36)}${`${days} d`.padStart(6)}${"before".padStart(8)}`);
const real = { ok: "yes", missing: "didn't say (older apps, scripts)", unsupported: "can't say", unavailable: "Apple or we didn't answer", failed: "Apple or we said no", late: "took too long", wrong: "a fake", replayed: "used before", unknown: "a key we don't have", error: "our mistake" };
show("How many poos?", all(ask(people), ["poos", "people who sent one", "and another over 20 hours later"]));
show("How soon does a pal react?", all(ask(answers), ["under 5 min", "under an hour", "under a day", "later", "never"]));
show("Does anybody come? The most in a loo at once", pick({ loo_of_1: "1", loo_of_2: "2", loo_of_3: "3", loo_of_4_to_7: "4 to 7", loo_of_8_up: "8 or more", me_too: "went too, once there" }));
show("Is it fun? How long the pooper stayed", pick(lengths("sat")));
show("How it ended for the pooper", pick({ flushed: "flushed", nodded_off: "phone away 10 minutes" }));
show("And how long a visitor stayed", pick(lengths("visited")));
show("Which toy? Visits where somebody", pick({ had_company: "had company", chucked: "chucked", poured: "poured", flung: "flung", reacted: "picked an emoji", left_something: "found what a pal left", streak_up: "saw a streak go up", got_one_in: "got one in the 🚽", splatted: "got somebody in the face" }));
show("Loos where", pick({ loo_filled: "they filled it (25)" }));
show("Poos sent with", pick({ sent_own_words: "their own words", sent_our_line: "one of our lines" }));
show("Poos they'd forgotten", pick({ added_earlier: "added later, for pals to see" }));
show("Something's brewing 🚨", pick({ brewed: "sent", brewed_landed: "and landed" }));
show("Reactions sent", pick({ reacted_quick: "one of the eight", reacted_any: "any other emoji", reacted_picture: "a genmoji, sticker or drawing", drew_poo: "(and drew their own poo)", reacted_from_push: "(from the notification itself)" }));
show("How much gets chucked?", pick({ chucked_by_sender: "by poopers", chucked_by_pal: "by visitors" }));
show("Phones' owners told that", pick({
  pushed_drop: "a pal went", pushed_drop_too: "a pal is going too", pushed_company: "company came in", pushed_reaction: "a pal reacted", pushed_picture: "a pal made them something", pushed_details: "a pal showed them how it went",
  pushed_pal: "they've a new pal", pushed_ask: "somebody asked", pushed_opened: "an invite was opened", pushed_signup: "an invite signed up", pushed_streak: "(and their streak went up)",
}));
show("Did telling somebody work? People told, except of company", pick({
  told_reached: "their phone was sent it", told_no_phone: "no phone to ping", told_refused: "a push service refused it", told_no_answer: "no push service answered",
}));
show("Pings that waited for a phone until they weren't news", pick({ missed_too_old: "given up on" }));
show("Pushes that should have been taken and were refused, of any kind", pick({ push_refused: "refused" }));
show("Can we ping them? Phones, once each day they're open", pick({
  pings_on: "yes", pings_off: "they said no", pings_never_asked: "iOS never asked them", pings_broken: "allowed, but couldn't register",
}));
const weekly = counted.used_this_week;
known.add("used_this_week");
for (const [what, title] of [["account", "New accounts"], ["code", "Sign-in codes sent"], ["signin", "Sign-ins"], ["find", "Looking for pals"]]) {
  show(`${title}: is it the real app?`, pick(Object.fromEntries(Object.entries(real).map(([answer, words]) => [`proof_${what}_${answer}`, words]))));
}
const steps = { challenge: "asking us for a challenge", make: "making its key", attest: "asking Apple about the key", keep: "giving us the key", sign: "signing" };
show("Why had a phone no proof? Where it got to", Object.keys(counted).filter((name) => name.startsWith("proof_why_")).sort().map((name) => {
  known.add(name);
  const [, answer, step, why] = name.match(/^proof_why_([a-z]+)_([a-z]+)_?(.*)$/);
  return [`${answer}: ${steps[step] ?? "a reason we don't know"}${why && `, ${why.replaceAll("_", " ")}`}`, counted[name]];
}));
show("Keys phones sent us", pick({ proof_key_ok: "kept", proof_key_wrong: "refused" }));
show("How many phones open it in a week, on average?", [["phones", weekly && { now: Math.round((weekly.now * 7) / days), before: Math.round((weekly.before * 7) / days) }]]);
show("Do they come back? Phones that", pick({
  first_app: "started being counted", again_w1_app: "again a week later", again_w2_app: "two weeks later", again_w4_app: "four", again_w8_app: "eight",
  first_loo: "first had company in a loo", again_w1_loo: "again a week later", again_w2_loo: "two weeks later", again_w4_loo: "four", again_w8_loo: "eight",
  first_drawing: "first drew something", again_w1_drawing: "again a week later", again_w2_drawing: "two weeks later", again_w4_drawing: "four", again_w8_drawing: "eight",
}));
show("Where do they drop off?", pick({ opened: "opened the app", send_sheet: "opened the send page (older apps)", drop_logged: "sent or logged it", push_tapped: "tapped a pal's push", came_in: "and got in", came_too_late: "but they'd gone", couldnt_come_in: "but couldn't get a line", barged_in: "got in from the feed" }));
show("Pals who came after the flush", pick({
  late_alone: "got in, and they'd gone", late_met: "got in, and they were back", came_back_to_pal: "times the pooper came back and the pal was there", came_back_after_pal: "and the pal had gone",
}));
show("\"How'd it go?\", once it was open", pick({ details_saved: "answered", details_skipped: "closed empty", shown_details: "(poos shown to an inner bowl)", kept_picture: "(private pictures added)" }));
show("Badges", pick({ badge_earned: "earned", badge_tapped: "tapped, to see what it's for" }));
show("Your year, or month", pick({ saw_review: "opened" }));
show("What failed?", pick({ never_connected: "gave up without a line", never_got_back: "lost it, and gave up", loo_full: "loo was full" }));
const ended = { worked: "worked", failed: "failed", cancelled: "stopped" };
const took = { under_300ms: "under 0.3 s", under_1s: "under 1 s", under_3s: "under 3 s", under_10s: "under 10 s", longer: "longer" };
show("Did logging a poo work, and how long did it take?", pick(Object.fromEntries(Object.entries(ended).flatMap(([how, words]) =>
  Object.entries(took).map(([time, long]) => [`did.drop-log.${how}.${time}`, `${words}, ${long}`])))).filter(([, one]) => one));
show("Is it growing?", pick({
  email_code_sent: "codes emailed", email_code_used: "and used", phone_code_sent: "codes texted", phone_code_used: "and used", signup_done: "signed up", invite_sent: "invites sent", invite_accepted: "invites accepted",
}));
const rest = Object.keys(counted).filter((name) => !known.has(name));
if (rest.length) show("Counted, but not above", all(counted, rest));
