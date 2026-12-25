"use client";
import { APP_NAME, OWNER_NAME, SUPABASE_URL, TZ } from "./config";
import { sb } from "./supabase";

/** Copies the names, time zone and project address from brain.config.ts to the database when they differ, for the scheduled jobs, the bots and your action items. */
export async function syncSettings() {
  const { data, error } = await sb().from("brain_settings").select("app_name, owner_name, time_zone, project_url").maybeSingle();
  if (error || (data?.app_name === APP_NAME && data.time_zone === TZ && data.project_url === SUPABASE_URL && data.owner_name === OWNER_NAME)) return;
  const saved = await sb().rpc("save_brain_settings", { p_app_name: APP_NAME, p_time_zone: TZ, p_project_url: SUPABASE_URL, p_owner_name: OWNER_NAME });
  if (saved.error) console.warn("The name, time zone and project address were not saved to the database:", saved.error.message);
}
