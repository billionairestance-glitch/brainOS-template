"use client";
import { APP_NAME, SUPABASE_URL, TZ } from "./config";
import { sb } from "./supabase";

/** Copies the name, time zone and project address from brain.config.ts to the database when they differ, for the scheduled jobs and the bots. */
export async function syncSettings() {
  const { data, error } = await sb().from("brain_settings").select("app_name, time_zone, project_url").maybeSingle();
  if (error || (data?.app_name === APP_NAME && data.time_zone === TZ && data.project_url === SUPABASE_URL)) return;
  const saved = await sb().rpc("save_brain_settings", { p_app_name: APP_NAME, p_time_zone: TZ, p_project_url: SUPABASE_URL });
  if (saved.error) console.warn("The name, time zone and project address were not saved to the database:", saved.error.message);
}
