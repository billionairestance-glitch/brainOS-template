"use client";
import { APP_NAME, TZ } from "./config";
import { sb } from "./supabase";

/** Copies the name and time zone from brain.config.ts to the database when they differ, for the scheduled jobs and the bots. */
export async function syncSettings() {
  const { data, error } = await sb().from("brain_settings").select("app_name, time_zone").maybeSingle();
  if (error || (data?.app_name === APP_NAME && data.time_zone === TZ)) return;
  const saved = await sb().rpc("save_brain_settings", { p_app_name: APP_NAME, p_time_zone: TZ });
  if (saved.error) console.warn("The name and time zone were not saved to the database:", saved.error.message);
}
