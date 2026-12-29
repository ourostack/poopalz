import { DurableObject } from "cloudflare:workers";
import { tell, type Note } from "./context";
import type { Env } from "./env";

const TRIES_EVERY_MS = 60_000;

/**
 * Pings about one person that couldn't be sent because the database was down. This has storage of its own, so they're
 * safe here, and it tries every minute until the database is back, oldest first. After two days one is too old to be
 * news, and it's counted with what a phone missed for as long.
 */
export class Unsent extends DurableObject<Env> {
  async keep(notes: Note[]): Promise<void> {
    for (const note of notes) this.ctx.storage.put(keyOf(note), note);
    if ((await this.ctx.storage.getAlarm()) === null) await this.ctx.storage.setAlarm(Date.now() + TRIES_EVERY_MS);
  }

  /** They've been told this one from `missed`. */
  async forget(to: string, kind: string, at: string): Promise<void> {
    for (const [key, note] of await this.ctx.storage.list<Note>({ prefix: `${at} ` })) {
      if (note.messages[0].payload.kind !== kind) continue;
      const left = note.to.filter((one) => one !== to);
      if (left.length > 0) this.ctx.storage.put(key, { ...note, to: left });
      else this.ctx.storage.delete(key);
    }
  }

  override async alarm(): Promise<void> {
    // First, so being cut off part way still leaves another go.
    await this.ctx.storage.setAlarm(Date.now() + TRIES_EVERY_MS);
    for (const [key, note] of await this.ctx.storage.list<Note>()) {
      let left: Note[] = [];
      try {
        left = await tell({ env: this.env, exec: this.ctx }, note, true);
      } catch (err) {
        console.error("still can't tell them", err);
        return;
      }
      this.ctx.storage.delete(key);
      for (const one of left) this.ctx.storage.put(keyOf(one), one);
      await this.ctx.storage.sync();
      if (left.length > 0) return;
    }
    if ((await this.ctx.storage.list({ limit: 1 })).size === 0) await this.ctx.storage.deleteAlarm();
  }
}

const keyOf = (note: Note) => `${note.at} ${note.id}`;
