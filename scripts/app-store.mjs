#!/usr/bin/env node
// Makes the App Store page match distribution/app-store.json, and submits it.
//   node scripts/app-store.mjs listing                 words, categories, age rating, price, availability, review contact
//   node scripts/app-store.mjs screenshots <folder>    replaces the 6.9" screenshots with the folder's PNGs, in name order
//   node scripts/app-store.mjs screenshots <folder> APP_IPHONE_DUO    the same for another display (here the iPhone Duo)
//   node scripts/app-store.mjs submit <build>          attaches the build and submits, released as soon as it's approved
// Safe to run again. App Privacy answers are the one thing Apple's API key can't set.
import { createHash } from "node:crypto";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { asc } from "./asc.mjs";

const root = join(import.meta.dirname, "..");
const { app, version, ageRating } = JSON.parse(readFileSync(join(root, "distribution/app-store.json"), "utf8"));
const kit = JSON.parse(readFileSync(join(root, "distribution/apple-distribution.json"), "utf8"));

async function call(method, path, body) {
  const r = await asc(method, path, body);
  if (r.status >= 400) throw new Error(`${method} ${path}: ${r.status} ${JSON.stringify(r.json?.errors?.map((e) => [e.code, e.detail, e.meta?.associatedErrors]))}`);
  return r.json?.data;
}
const ref = (type, id) => ({ data: { type, id } });
const patch = (type, id, attributes, relationships) => call("PATCH", `/v1/${type}/${id}`, { data: { type, id, attributes, relationships } });
const post = (type, attributes, relationships, path = `/v1/${type}`) => call("POST", path, { data: { type, attributes, relationships } });
const maybe = async (path) => { const r = await asc("GET", path); return r.status === 404 ? null : r.json?.data ?? null; };

const [store] = await call("GET", `/v1/apps/${app.id}/appStoreVersions?filter[appStoreState]=PREPARE_FOR_SUBMISSION,DEVELOPER_REJECTED,REJECTED,METADATA_REJECTED&limit=1`);
if (!store) throw new Error("no version is open for editing");
const [words] = await call("GET", `/v1/appStoreVersions/${store.id}/appStoreVersionLocalizations`);

async function listing() {
  const [info] = await call("GET", `/v1/apps/${app.id}/appInfos`);
  const [infoWords] = await call("GET", `/v1/appInfos/${info.id}/appInfoLocalizations`);
  await patch("apps", app.id, { contentRightsDeclaration: app.contentRights });
  await patch("appInfos", info.id, undefined, { primaryCategory: ref("appCategories", app.categories[0]), secondaryCategory: ref("appCategories", app.categories[1]) });
  await patch("appInfoLocalizations", infoWords.id, { privacyPolicyUrl: app.privacyPolicyUrl });
  const rating = await call("GET", `/v1/appInfos/${info.id}/ageRatingDeclaration`);
  await patch("ageRatingDeclarations", rating.id, ageRating);
  // app-store.yml sends the version's number and What's New, once a first version is approved.
  const { copyright, description, versionString, whatsNew, ...urls } = version;
  await patch("appStoreVersions", store.id, { copyright, releaseType: "AFTER_APPROVAL" });
  await patch("appStoreVersionLocalizations", words.id, { ...urls, description: description.join("\n") });

  // A new app comes with a price schedule that has no price in it.
  if (!(await maybe(`/v1/appPriceSchedules/${app.id}/manualPrices`))?.length) {
    const points = await call("GET", `/v1/apps/${app.id}/appPricePoints?filter[territory]=USA&limit=200`);
    const point = points.find((p) => p.attributes.customerPrice === app.price);
    const priced = await asc("POST", "/v1/appPriceSchedules", {
      data: { type: "appPriceSchedules", relationships: { app: ref("apps", app.id), baseTerritory: ref("territories", "USA"), manualPrices: { data: [{ type: "appPrices", id: "${price}" }] } } },
      included: [{ type: "appPrices", id: "${price}", attributes: { startDate: null }, relationships: { appPricePoint: ref("appPricePoints", point.id) } }],
    });
    if (priced.status >= 400) throw new Error(`price: ${JSON.stringify(priced.json.errors)}`);
  }
  if (!(await maybe(`/v1/apps/${app.id}/appAvailabilityV2`))) {
    const territories = await call("GET", "/v1/territories?limit=200");
    const ids = territories.map((t, i) => ({ local: `\${t${i}}`, id: t.id }));
    const made = await asc("POST", "/v2/appAvailabilities", {
      data: { type: "appAvailabilities", attributes: { availableInNewTerritories: true }, relationships: { app: ref("apps", app.id), territoryAvailabilities: { data: ids.map((t) => ({ type: "territoryAvailabilities", id: t.local })) } } },
      included: ids.map((t) => ({ type: "territoryAvailabilities", id: t.local, attributes: { available: true }, relationships: { territory: ref("territories", t.id) } })),
    });
    if (made.status >= 400) throw new Error(`availability: ${JSON.stringify(made.json.errors)}`);
  }

  // The contact comes from the TestFlight review contact, which CI sets from repository secrets.
  const beta = (await call("GET", `/v1/apps/${app.id}/betaAppReviewDetail`)).attributes;
  const { contactFirstName, contactLastName, contactPhone, contactEmail } = beta;
  const review = { contactFirstName, contactLastName, contactPhone, contactEmail, demoAccountRequired: false,
    notes: kit.channels[0].testflight.betaReview.notes };
  const detail = await maybe(`/v1/appStoreVersions/${store.id}/appStoreReviewDetail`);
  if (detail) await patch("appStoreReviewDetails", detail.id, review);
  else await post("appStoreReviewDetails", review, { appStoreVersion: ref("appStoreVersions", store.id) });
  console.log("The listing is set.");
}

// Only the named display's set is replaced, so uploading the iPhone Duo's screenshots leaves the 6.9" ones alone.
async function screenshots(folder, displayType = "APP_IPHONE_67") {
  if (!/^APP_[A-Z0-9_]+$/.test(displayType)) throw new Error(`"${displayType}" isn't a screenshot display type, such as APP_IPHONE_67 or APP_IPHONE_DUO`);
  const sets = await call("GET", `/v1/appStoreVersionLocalizations/${words.id}/appScreenshotSets`);
  for (const set of sets.filter((s) => s.attributes.screenshotDisplayType === displayType)) await call("DELETE", `/v1/appScreenshotSets/${set.id}`);
  const set = await post("appScreenshotSets", { screenshotDisplayType: displayType }, { appStoreVersionLocalization: ref("appStoreVersionLocalizations", words.id) });
  for (const fileName of readdirSync(folder).filter((f) => f.endsWith(".png")).sort()) {
    const bytes = readFileSync(join(folder, fileName));
    const shot = await post("appScreenshots", { fileName, fileSize: bytes.length }, { appScreenshotSet: ref("appScreenshotSets", set.id) });
    for (const op of shot.attributes.uploadOperations) {
      const sent = await fetch(op.url, { method: op.method, headers: Object.fromEntries(op.requestHeaders.map((h) => [h.name, h.value])), body: bytes.subarray(op.offset, op.offset + op.length) });
      if (!sent.ok) throw new Error(`${fileName}: upload answered ${sent.status}`);
    }
    await patch("appScreenshots", shot.id, { uploaded: true, sourceFileChecksum: createHash("md5").update(bytes).digest("hex") });
    console.log(`Uploaded ${fileName}`);
  }
}

async function submit(number) {
  const [build] = await call("GET", `/v1/builds?filter[app]=${app.id}&filter[version]=${number}&filter[processingState]=VALID`);
  if (!build) throw new Error(`build ${number} isn't ready`);
  await call("PATCH", `/v1/appStoreVersions/${store.id}/relationships/build`, ref("builds", build.id));
  const open = await call("GET", `/v1/reviewSubmissions?filter[app]=${app.id}&filter[state]=READY_FOR_REVIEW&filter[platform]=IOS`);
  const submission = open[0] ?? (await post("reviewSubmissions", { platform: "IOS" }, { app: ref("apps", app.id) }));
  if (!(await call("GET", `/v1/reviewSubmissions/${submission.id}/items`)).length) {
    await post("reviewSubmissionItems", undefined, { reviewSubmission: ref("reviewSubmissions", submission.id), appStoreVersion: ref("appStoreVersions", store.id) });
  }
  await patch("reviewSubmissions", submission.id, { submitted: true });
  console.log((await call("GET", `/v1/appStoreVersions/${store.id}`)).attributes.appStoreState);
}

const [action, argument, option] = process.argv.slice(2);
const actions = { listing, screenshots, submit };
if (!actions[action] || (action !== "listing" && !argument)) { console.error("usage: app-store.mjs listing | screenshots <folder> [display type] | submit <build>"); process.exit(2); }
await (action === "screenshots" ? screenshots(argument, option) : actions[action](argument));
