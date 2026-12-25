// POST /functions/v1/setup-status   (owner's session only, verify_jwt = true)
// Body: {} | { "test_ai": true } (sends Gemini one tiny real request)
// Tells the Setup page which secrets are in place. Answers only with yes / no / rejected, never with a value.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { adminClient, authorizeOwner, CORS_HEADERS, errorMessage, json } from "../_shared/core.ts";
import { aiText } from "../_shared/ai.ts";
import { aiState, secretStatus } from "../_shared/setup.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS_HEADERS });
  if (req.method !== "POST") return json(405, { error: "POST only" });
  try {
    if (!(await authorizeOwner(req, adminClient()))) return json(401, { error: "unauthorized" });
    const body = await req.json().catch(() => ({})) as { test_ai?: boolean };
    if (body.test_ai) {
      return json(200, await aiState(() => aiText({ system: "Answer with one word.", user: "Say ready.", effort: "low", maxTokens: 500 })));
    }
    return json(200, await secretStatus((name) => Deno.env.get(name), fetch));
  } catch (e) {
    return json(500, { error: errorMessage(e) });
  }
});
