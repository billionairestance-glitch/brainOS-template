// node supabase/functions/_tests/ai.test.ts   (what happens when Gemini is slow or overloaded; no network)
const env: Record<string, string> = { GEMINI_API_KEY: "k", GEMINI_CALL_BUDGET_MS: "600", GEMINI_FALLBACK_RESERVE_MS: "300", GEMINI_REQUEST_TIMEOUT_MS: "500", GEMINI_RETRY_BASE_MS: "10" };
(globalThis as Record<string, unknown>).Deno = { env: { get: (n: string) => env[n] } };
let bad = 0;
const awake = setInterval(() => {}, 1000); // timeouts alone do not keep Node running
const check = (name: string, ok: boolean, got?: unknown) => { if (!ok) bad++; console.log(ok ? "PASS " : "FAIL ", name, ok ? "" : got); };
type Way = "ok" | "hang" | 503 | 429 | 403;
let plan: Record<string, Way> = {}, calls: string[] = [];
globalThis.fetch = ((_u: string, o: RequestInit) => {
  const model = JSON.parse(String(o.body)).model as string, way = plan[model.includes("lite") ? "lite" : "main"];
  calls.push(model.includes("lite") ? "lite" : "main");
  if (way === "hang") return new Promise((_r, no) => o.signal!.addEventListener("abort", () => no(o.signal!.reason)));
  if (way !== "ok") return Promise.resolve(new Response("{}", { status: way }));
  return Promise.resolve(new Response(JSON.stringify({ model, steps: [{ type: "model_output", content: [{ type: "text", text: "hi" }] }] })));
}) as typeof fetch;
let copy = 0;
const run = async (p: Record<string, Way>, again?: { aiText: (o: { system: string; user: string }) => Promise<{ model: string }> }) => {
  plan = p; calls = [];
  const ai = again ?? await import(`../_shared/ai.ts?${++copy}`), t = Date.now();
  try { return { ai, model: (await ai.aiText({ system: "s", user: "u" })).model as string, ms: Date.now() - t }; }
  catch (e) { return { ai, reason: (e as { reason?: string }).reason, message: (e as Error).message, ms: Date.now() - t }; }
};
let r = await run({ main: "ok", lite: "ok" });
check("the main model answers", !!r.model && !r.model.includes("lite") && calls.join() === "main", r);
r = await run({ main: "hang", lite: "ok" });
check("the main model hangs: the fallback still gets its turn", !!r.model?.includes("lite") && r.ms < 600, r);
r = await run({ main: "ok", lite: "ok" }, r.ai);
check("right after that the fallback goes first", calls.join() === "lite", calls);
r = await run({ main: 503, lite: "ok" });
check("the main model is overloaded: the fallback answers", !!r.model?.includes("lite"), r);
r = await run({ main: "hang", lite: "hang" });
check("both hang: busy, within the budget", r.reason === "busy" && r.ms < 900, r);
r = await run({ main: 503, lite: 503 });
check("both overloaded: busy", r.reason === "busy", r);
r = await run({ main: 429, lite: "ok" });
check("quota used up is not called busy", r.reason === "rate_limited" && !calls.includes("lite"), r);
r = await run({ main: 403, lite: "ok" });
check("a bad key is not called busy", r.reason === "auth", r);
env.GEMINI_FALLBACK_MODEL = "";
r = await run({ main: "hang", lite: "ok" });
check("without a fallback the main model gets all the time", r.reason === "busy" && !calls.includes("lite") && r.ms >= 480, r);
console.log(bad ? `${bad} FAILED` : "\nALL PASSED");
clearInterval(awake);
if (bad) throw new Error("tests failed");
