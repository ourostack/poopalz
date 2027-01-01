// What an invite says, on the page, in the link preview and on its card. The text message itself is the app's.

export const BROKEN = {
  title: "This invite has gone down the drain",
  words: "The link is old or was changed. Ask your pal to send you a fresh one from the app.",
  // The list is still open to them, but there's no invite to keep for it.
  noAndroidYet: "The link is old or was changed. Poopalz is only on iPhone so far, so ask your pal for a fresh one once it’s on Android. Want us to tell you when?",
};
export const previewTitle = ({ name }) => `${name} invited you to Poopalz 💩`;
export const previewWords = ({ handle }) => `When one of you goes, the other one knows. Join @${handle} on Poopalz.`;
export const page = ({ name, handle }) => ({
  title: `${name} saved you a seat`,
  words: `Poopalz tells your pals when you poop, and they high-five you for it. ${name} (@${handle}) wants you in.`,
});
/** The same invite, opened on Android while there's no app for it. */
export const noAndroidYet = ({ name, handle }) => `${name} (@${handle}) saved you a seat, but Poopalz is only on iPhone so far. Want to know when you can sit down?`;
/** The one message to someone on the Android list. */
export const launchEmail = (link) => ({
  subject: "Poopalz is on Android 💩",
  text: `You asked us to tell you, so: Poopalz is on Android. Have a seat.\n\n${link}\n\nThis is the only email you'll get about it. We've deleted your address from the list.`,
});

// The card's font has these letters and no others.
const DRAWABLE = /^[\u0020-\u007E\u00A0-\u00AC\u00AE-\u00FF\u0100-\u0113\u0116-\u0127\u012A-\u012B\u012E-\u0137\u0139-\u013E\u0141-\u0148\u014A-\u014D\u0150-\u0161\u0164-\u0165\u016A-\u017E\u01CD-\u01CE\u0218-\u021B\u0237\u2018\u2019\u201C\u201D\u2026]+$/;
/** The card's two lines. A name the font can't draw gives way to the handle, which it always can. */
export function cardLines({ name, handle }) {
  const plain = name.replace(/\p{Extended_Pictographic}|\u200D|\uFE0F/gu, "").trim();
  return [`${plain && DRAWABLE.test(plain) ? plain : `@${handle}`} saved you a seat`, `@${handle} wants to be your pal on Poopalz`];
}
