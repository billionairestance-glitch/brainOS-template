"use client";
import { useEffect, useSyncExternalStore } from "react";
import { invoke, sb } from "./supabase";

type AiState = "works" | "busy" | "quota" | "failed";
type SecretState = "missing" | "invalid" | "ok" | "unknown";
export type Setup = {
  /** the Edge Functions answer; null = could not be checked */
  functions: boolean | null;
  gemini: SecretState; ingest: SecretState; fathom: SecretState;
  /** the scheduled jobs know where to call */
  jobs: boolean;
  /** a recording has arrived */
  recorded: boolean;
  /** a Grok bot has used a key */
  bots: boolean;
};

/** Required steps that are still open. Fathom and Grok are optional and never counted. */
export const openSteps = (s: Setup) => [s.functions === true, s.gemini === "ok" || s.gemini === "unknown", s.jobs].filter((ok) => !ok).length;

const DONE = "brain-setup-done";

const TESTED = "brain-ai-tested";
const flag = (k: string) => { try { return localStorage.getItem(k) === "1"; } catch { return false; } };

type AiTest = { state: AiState | "testing" | null; model?: string; detail?: string };
let now: { setup: Setup | null; checking: boolean; ai: AiTest } = { setup: null, checking: false, ai: { state: null } };
const listeners = new Set<() => void>();
const set = (v: Partial<typeof now>) => { now = { ...now, ...v }; listeners.forEach((l) => l()); };

/** Google accepting the key doesn't prove that the AI answers: this sends one tiny real request. */
export async function testAi() {
  if (now.ai.state === "testing") return;
  set({ ai: { state: "testing" } });
  const r = await invoke<{ ai: AiState; model?: string; detail?: string }>("setup-status", { test_ai: true });
  const ai: AiTest = r.ok ? { state: r.data.ai, model: r.data.model, detail: r.data.detail } : { state: "failed", detail: r.message };
  if (ai.state === "works") try { localStorage.setItem(TESTED, "1"); } catch { /* tested again next time */ }
  set({ ai });
}

export async function checkSetup() {
  if (now.checking) return;
  set({ checking: true });
  const [fn, settings, fathom, keys] = await Promise.all([
    invoke<Pick<Setup, "gemini" | "ingest" | "fathom">>("setup-status", {}),
    sb().from("brain_settings").select("project_url").maybeSingle(),
    sb().from("sources").select("id", { count: "exact", head: true }).eq("origin", "fathom"),
    sb().from("agent_keys").select("id", { count: "exact", head: true }).not("first_used_at", "is", null),
  ]);
  const none = { gemini: "missing", ingest: "missing", fathom: "missing" } as const;
  // A function that is not there answers 404, or nothing at all (the browser hides the answer: status 0).
  const setup: Setup = {
    ...(fn.ok ? fn.data : none), functions: fn.ok ? true : fn.status === 404 || fn.status === 0 ? false : null,
    jobs: !!settings.data?.project_url, recorded: (fathom.count ?? 0) > 0, bots: (keys.count ?? 0) > 0,
  };
  try { if (openSteps(setup) === 0) localStorage.setItem(DONE, "1"); else localStorage.removeItem(DONE); } catch { /* the next visit checks again */ }
  set({ setup, checking: false });
  if (setup.gemini === "ok" && now.ai.state === null) { if (flag(TESTED)) set({ ai: { state: "works" } }); else if (location.pathname.includes("/setup")) void testAi(); }
}

const subscribe = (l: () => void) => { listeners.add(l); return () => { listeners.delete(l); }; };
const START = now;
/** The Setup page checks on every visit; the menu only until everything required has been done once in this browser. */
export function useSetup(always = false) {
  const v = useSyncExternalStore(subscribe, () => now, () => START);
  useEffect(() => { if (always || (!now.setup && !flag(DONE))) void checkSetup(); }, [always]);
  return v;
}
