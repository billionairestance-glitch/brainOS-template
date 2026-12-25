import config from "../../brain.config";

/** brain.config.ts, checked. The rest of the app reads its settings from here. */
export const APP_NAME = config.appName.trim() || "BrainOS";
export const OWNER_NAME = config.ownerName.trim();
export const LOGO = config.logo.trim();
export const SUPABASE_URL = config.supabaseUrl.trim().replace(/\/+$/, "");
export const SUPABASE_PUBLISHABLE_KEY = config.supabasePublishableKey.trim();

function validZone(zone: string) {
  try {
    new Intl.DateTimeFormat("en-GB", { timeZone: zone });
    return true;
  } catch {
    return false;
  }
}
const zone = config.timeZone.trim() || "UTC";
export const TZ = validZone(zone) ? zone : "UTC";
/** "Belgrade" for "Europe/Belgrade", "New York" for "America/New_York" */
export const TZ_LABEL = TZ.split("/").pop()!.replace(/_/g, " ");

/** "abcdefghijklmnop" for https://abcdefghijklmnop.supabase.co; null for a custom or local address */
export const PROJECT_REF = /^https:\/\/([a-z0-9]+)\.supabase\.co$/.exec(SUPABASE_URL)?.[1] ?? null;
const dash = `https://supabase.com/dashboard/project/${PROJECT_REF ?? "_"}`;
export const DASHBOARD = { secrets: `${dash}/functions/secrets`, users: `${dash}/auth/users` };

/** Commands shown during setup. The version is fixed: a new major version of the tool may change what they mean. */
const ref = PROJECT_REF ?? "<your-project-ref>";
export const CLI = {
  database: ["npx supabase@3 login", `npx supabase@3 link --project-ref ${ref}`, "npx supabase@3 db push --remote --dry-run", "npx supabase@3 db push --remote"],
  functions: `npx supabase@3 functions deploy --remote=${ref} --use-api`,
};

/** Secret keys give full access to the database, so the app refuses to start with one. */
function isSecretKey(key: string) {
  if (/^sb_secret_/i.test(key)) return true;
  try {
    return JSON.parse(atob(key.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).role === "service_role";
  } catch {
    return false;
  }
}
export const SECRET_KEY_USED = isSecretKey(SUPABASE_PUBLISHABLE_KEY);

export type SettingCheck = { name: string; ok: boolean; hint: string };
export const CHECKS: SettingCheck[] = [
  { name: "supabaseUrl", ok: /^https?:\/\/[^\s/]+$/.test(SUPABASE_URL), hint: SUPABASE_URL ? "This is not a project URL. It looks like https://abcdefghijklmnop.supabase.co" : "Add your project URL" },
  { name: "supabasePublishableKey", ok: !!SUPABASE_PUBLISHABLE_KEY && !SECRET_KEY_USED, hint: SECRET_KEY_USED ? "This is a secret key. Use the publishable key" : "Add your publishable key" },
  { name: "timeZone", ok: validZone(zone), hint: `"${zone}" is not a time zone. Try "Europe/London"` },
];
export const CONFIGURED = CHECKS.every((c) => c.ok);

/** The moment a YYYY-MM-DD day starts in the owner's time zone. */
export function dayStart(day: string): number {
  const utc = Date.parse(`${day}T00:00:00Z`);
  const offset = (at: number) => {
    const p = Object.fromEntries(new Intl.DateTimeFormat("en-US", { timeZone: TZ, hourCycle: "h23", year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric" }).formatToParts(new Date(at)).map((x) => [x.type, +x.value]));
    return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - at;
  };
  return utc - offset(utc - offset(utc));
}
