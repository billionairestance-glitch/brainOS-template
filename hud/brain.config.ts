/**
 * Your settings. This is the only file you need to edit to make the app yours.
 * After your first sign-in the app copies the name and time zone to your database, so the nightly
 * and weekly jobs use them too.
 */
const config = {
  /** Shown in the menu, the browser tab, the sign-in page and to your Grok bots. Choose it before you add the starter team. */
  appName: "BrainOS",

  /** Your name as others say it on calls, usually your first name. It greets you, and action items under this name become your tasks. */
  ownerName: "",

  /** Your time zone, for example "Europe/London" or "America/New_York". Full list: https://en.wikipedia.org/wiki/List_of_tz_database_time_zones */
  timeZone: "UTC",

  /** Your logo: put a square image in hud/public/ and write its name here, for example "/logo.png". Empty = the animated sphere. */
  logo: "",

  /** Supabase → your project → Connect. Looks like https://abcdefghijklmnop.supabase.co */
  supabaseUrl: "",

  /** Supabase → Project Settings → API Keys → Publishable key. It is safe to publish. NEVER put a secret or service_role key here. */
  supabasePublishableKey: "",
};

export default config;
