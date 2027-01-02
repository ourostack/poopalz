// What this browser keeps for Poopalz: whether somebody turned reports off, and crash reports until they're sent. It keeps no
// other setting, because a browser that remembered an account would also have to keep its token, which is ourostack/poopalz#512.
import { openDatabase, result } from "@/lib/ouro/app-database";
import { startCrashReports } from "@/lib/ouro/crash-reports";
import type { Ended } from "./brain";

const name = "poopalz", countingOff = "poopalz.countingOff";

export const crashes = startCrashReports({
  app: name, address: "https://api.poopalz.com/v1/diagnostics", appVersion: "1", buildNumber: import.meta.env.VITE_BUILD, offSetting: countingOff,
});

export interface SettingJob { kind: "setting-read" | "setting-write" | "setting-delete"; input: { key: string; value?: unknown } }

export async function setting({ kind, input }: SettingJob): Promise<Ended> {
  if (input.key !== countingOff || kind === "setting-delete") return { result: { error: "unsupported" } };
  try {
    if (kind === "setting-write") {
      // This also deletes the crash reports that wait.
      await crashes.setOff(input.value === true);
      return { result: { value: null } };
    }
    const database = await openDatabase(name);
    try {
      const value: unknown = await result(database.transaction("data").objectStore("data").get(`setting:${countingOff}`));
      return { result: value === undefined ? { error: "missing" } : { value } };
    } finally {
      database.close();
    }
  } catch {
    return { result: { error: "locked" } };
  }
}
