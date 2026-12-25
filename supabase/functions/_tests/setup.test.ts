// node supabase/functions/_tests/setup.test.ts
import { aiState, secretStatus } from "../_shared/setup.ts";
let bad = 0;
const check = (name: string, ok: boolean, got?: unknown) => { if (!ok) bad++; console.log(ok ? "PASS " : "FAIL ", name, ok ? "" : got); };
const run = (env: Record<string, string>, status: number | null) =>
  secretStatus((n) => env[n], (() => status === null ? Promise.reject(new Error("offline")) : Promise.resolve(new Response("{}", { status }))) as unknown as typeof fetch);
const full = { GEMINI_API_KEY: "SECRET-gemini", INGEST_SHARED_SECRET: "SECRET-0123456789abcdef", FATHOM_WEBHOOK_SECRET: "whsec_SECRET" };
const s = (x: unknown) => JSON.stringify(x);
let r = await run({}, 200);
check("nothing set", s(r) === '{"gemini":"missing","ingest":"missing","fathom":"missing"}', r);
r = await run(full, 200);
check("all set", s(r) === '{"gemini":"ok","ingest":"ok","fathom":"ok"}', r);
check("no value leaves the function", !s(r).includes("SECRET"));
check("rejected key", (await run(full, 400)).gemini === "invalid");
check("quota used up is still a good key", (await run(full, 429)).gemini === "ok");
check("Google down", (await run(full, 503)).gemini === "unknown" && (await run(full, null)).gemini === "unknown");
r = await run({ INGEST_SHARED_SECRET: "short", FATHOM_WEBHOOK_SECRET: "https://x" }, 200);
check("unusable values", r.ingest === "invalid" && r.fathom === "invalid", r);
const fail = (reason?: string) => () => Promise.reject(Object.assign(new Error("x"), { reason }));
check("a real answer", s(await aiState(() => Promise.resolve({ model: "m" }))) === '{"ai":"works","model":"m"}');
check("overloaded, quota and other failures differ", (await aiState(fail("busy"))).ai === "busy" && (await aiState(fail("rate_limited"))).ai === "quota" && (await aiState(fail())).ai === "failed");
console.log(bad ? `${bad} FAILED` : "\nALL PASSED");
if (bad) throw new Error("tests failed");
