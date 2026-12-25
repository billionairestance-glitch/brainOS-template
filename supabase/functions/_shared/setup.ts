// What the Setup page may know about the secrets: a word for each, never the value.

/** missing = not set, invalid = set but unusable, ok = set (Gemini: and accepted by Google), unknown = could not be checked */
export type SecretState = "missing" | "invalid" | "ok" | "unknown";
export interface SecretStatus { gemini: SecretState; ingest: SecretState; fathom: SecretState }

/** What happened to one tiny real request. busy and quota are Google's side: there is nothing to fix. */
export type AiState = "works" | "busy" | "quota" | "failed";
export async function aiState(ask: () => Promise<{ model: string }>): Promise<{ ai: AiState; model?: string; detail?: string }> {
  try {
    return { ai: "works", model: (await ask()).model };
  } catch (e) {
    const reason = (e as { reason?: string }).reason;
    return { ai: reason === "busy" ? "busy" : reason === "rate_limited" ? "quota" : "failed", detail: e instanceof Error ? e.message.slice(0, 300) : undefined };
  }
}

/** Lists one model: free, uses no quota, and fails with a bad key. */
async function geminiState(key: string | undefined, get: typeof fetch): Promise<SecretState> {
  if (!key?.trim()) return "missing";
  try {
    const res = await get("https://generativelanguage.googleapis.com/v1beta/models?pageSize=1", {
      headers: { "x-goog-api-key": key },
      signal: AbortSignal.timeout(8000),
    });
    await res.body?.cancel();
    if (res.ok || res.status === 429) return "ok";
    return [400, 401, 403].includes(res.status) ? "invalid" : "unknown";
  } catch {
    return "unknown"; // Google did not answer: that says nothing about the key
  }
}

export async function secretStatus(env: (name: string) => string | undefined, get: typeof fetch): Promise<SecretStatus> {
  const ingest = env("INGEST_SHARED_SECRET"), fathom = env("FATHOM_WEBHOOK_SECRET");
  return {
    gemini: await geminiState(env("GEMINI_API_KEY"), get),
    ingest: !ingest ? "missing" : ingest.length >= 16 ? "ok" : "invalid",
    fathom: !fathom ? "missing" : fathom.startsWith("whsec_") ? "ok" : "invalid",
  };
}
