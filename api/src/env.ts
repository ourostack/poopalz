export interface Env {
  DB: D1Database;
  APNS_TEAM_ID?: string;
  APNS_TOPIC?: string;
  APNS_KEY_ID?: string;
  APNS_KEY_P8?: string;
  /** The Sign in with Apple key, used only to revoke a deleted account's sign-in. Skipped when absent. */
  APPLE_KEY_ID?: string;
  APPLE_KEY_P8?: string;
  /** Sends sign-in links. Email sign-in answers 503 when absent. */
  EMAIL?: { send(mail: { from: { email: string; name: string }; to: string; subject: string; text: string; html?: string }): Promise<unknown> };
  EMAIL_FROM?: string;
  /** Keys the hashes of emails kept for finding pals. Finding pals answers 503 when absent; everything else works. */
  CONTACT_PEPPER?: string;
  /** Who hears about a reported pal. */
  REPORTS_TO?: string;
}
