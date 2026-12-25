"use client";
import { useState } from "react";
import { useBrain } from "../brain/BrainProvider";
import { invoke } from "../supabase";
import { friendly } from "./fmt";

/** Without the AI a note only shows its own first lines: say so, instead of passing them off as a summary. */
export const summaryText = (n: { summary: string | null; summary_by?: string | null }) => (!n.summary ? "" : n.summary_by === "excerpt" ? `First lines: ${n.summary}` : n.summary);

/** Reads one note with the AI again (auto-tag): summary, tags, action items and decisions. */
export function useRetryAi() {
  const { pushToast, dataChanged } = useBrain();
  const [busy, setBusy] = useState(false);
  async function retry(noteId: string): Promise<boolean> {
    if (busy) return false;
    setBusy(true);
    const r = await invoke<{ tagged: unknown[]; failed: { error: string }[] }>("auto-tag", { note_id: noteId });
    setBusy(false);
    const error = !r.ok ? r.message : r.data.tagged.length ? null : r.data.failed[0]?.error ?? "The AI did not get to it";
    if (error) { pushToast({ level: "warn", title: "The AI could not read this note yet", body: friendly(error) }); return false; }
    pushToast({ level: "info", title: "Summary, tags and action items are ready" });
    dataChanged();
    return true;
  }
  return { busy, retry };
}
