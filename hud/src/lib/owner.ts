"use client";
import { sb } from "./supabase";

/** no-database = the project answers, but the setup files were not applied yet; offline = no answer */
export type Door = "create" | "sign-in" | "no-database" | "offline";
const notInstalled = (code?: string) => code === "PGRST202" || code === "42883";

/** What the sign-in page should offer. */
export async function door(): Promise<Door> {
  const { data, error } = await sb().rpc("brain_has_owner");
  if (error) return notInstalled(error.code) ? "no-database" : "offline";
  return data ? "sign-in" : "create";
}

/** The first person to sign in becomes the owner. Anything unclear counts as fine: row-level security still guards the data. */
export async function claim(): Promise<"claimed" | "owner" | "taken" | "no-database"> {
  const { data, error } = await sb().rpc("claim_brain");
  if (error) return notInstalled(error.code) ? "no-database" : "owner";
  return data === "claimed" || data === "taken" ? data : "owner";
}
