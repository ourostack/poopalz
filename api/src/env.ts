import type { Room } from "./room";
import type { Unsent } from "./unsent";

export interface Env {
  /** The commit this was deployed from, so a deploy can see it live (deploy-workers.yml). Absent on a local Worker. */
  COMMIT?: string;
  DB: D1Database;
  /** PostHog's project key, which is public. It gets no totals when absent. */
  POSTHOG_KEY?: string;
  /** The loos, by name. */
  ROOMS: DurableObjectNamespace<Room>;
  /** Pings that wait for the database to come back, by who they're about. */
  UNSENT: DurableObjectNamespace<Unsent>;
  /** Which app a proof has to come from (src/attest.ts). */
  APP_ATTEST_ID?: string;
  APNS_TEAM_ID?: string;
  APNS_TOPIC?: string;
  APNS_KEY_ID?: string;
  APNS_KEY_P8?: string;
  /** Where a local Worker sends pushes, because it can't speak HTTP/2 to Apple (scripts/walk-api.mjs). Never set in production. */
  APNS_RELAY?: string;
  /** Where a local Worker sends sign-in texts instead of Twilio (scripts/walk-api.mjs). Never set in production. */
  TEXT_RELAY?: string;
  /** The Sign in with Apple key, used only to revoke a deleted account's sign-in. Skipped when absent. */
  APPLE_KEY_ID?: string;
  APPLE_KEY_P8?: string;
  /** The web client ID the Android app signs in to Google with. Google sign-in answers 503 when absent. */
  GOOGLE_CLIENT_ID?: string;
  /** A Firebase service account's JSON key. Pushes to Android phones are skipped when absent. */
  FCM_SERVICE_ACCOUNT?: string;
  /** The key that shows browsers' push services it's us, as a P-256 JWK. Pushes to browsers are skipped when absent. */
  WEB_PUSH_KEY?: string;
  /** Sends sign-in codes and links. Email sign-in answers 503 when absent. */
  EMAIL?: { send(mail: { from: { email: string; name: string }; to: string; replyTo?: string; subject: string; text: string; html?: string; attachments?: { disposition: "attachment"; filename: string; type: string; content: Uint8Array }[] }): Promise<unknown> };
  EMAIL_FROM?: string;
  /** Texts sign-in codes through Twilio Verify. Signing in by phone answers 503 when any is absent. */
  TWILIO_KEY_SID?: string;
  TWILIO_KEY_SECRET?: string;
  TWILIO_VERIFY_SERVICE?: string;
  /** The approved wording of the text. Twilio's default when absent. */
  TWILIO_VERIFY_TEMPLATE?: string;
  /** Keys the hashes of emails kept for finding pals. Finding pals answers 503 when absent; everything else works. */
  CONTACT_PEPPER?: string;
  /** Poopalz's board on the idea service. Deleted accounts' ideas wait when absent. */
  IDEAS_BOARD?: string;
  /** Who answers mail to EMAIL_FROM, reports included. */
  REPORTS_TO?: string;
  /** Also gets the original of that mail. A secret, because this repository is public. */
  OWNER_EMAIL?: string;
}
