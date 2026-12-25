"use client";
import { APP_NAME, LOGO } from "@/lib/config";
import { BASE_PATH } from "@/lib/supabase";
import { CoreOrb } from "../cosmos/CoreOrb";

/** The logo from brain.config.ts, or the animated sphere when none is set. */
export function Logo({ size, busy }: { size: number; busy?: boolean }) {
  if (!LOGO) return <CoreOrb size={size} busy={busy} />;
  // eslint-disable-next-line @next/next/no-img-element -- static export: next/image would only pass it through
  return <img className="logo-img" src={`${BASE_PATH}${LOGO}`} alt={`${APP_NAME} logo`} width={size} height={size} />;
}
