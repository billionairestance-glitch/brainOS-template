"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { Copy, Field, Step } from "@/components/agents/parts";
import { ExtLink, Loading, PageHead } from "@/components/ui/ui";
import { APP_NAME, CLI, DASHBOARD, SUPABASE_URL, TZ_LABEL } from "@/lib/config";
import { checkSetup, openSteps, testAi, useSetup } from "@/lib/setup";

const newPassword = () => [...crypto.getRandomValues(new Uint8Array(24))].map((b) => b.toString(16).padStart(2, "0")).join("");

/** Where every secret goes: straight into Supabase, never into this app. */
function PasteSecret({ name, value }: { name: string; value?: string }) {
  return (
    <>
      <p>Open <ExtLink url={DASHBOARD.secrets}>Edge Functions → Secrets in Supabase ↗</ExtLink>, add a secret with this name, and paste the {value ? "password" : "key"} as its value.</p>
      <Field name="Name" value={name} copy={name} />
      {value && <Field name="Value" value={`${value.slice(0, 6)}…${value.slice(-4)}`} copy={value} />}
    </>
  );
}
const Problem = ({ children }: { children: React.ReactNode }) => <p className="alert warn" role="status" style={{ margin: 0 }}><span>{children}</span></p>;

/** The key is right; does the AI answer too? */
function AiResult({ ai }: { ai: ReturnType<typeof useSetup>["ai"] }) {
  const again = <button type="button" className="hud-btn sm" onClick={() => void testAi()}>Test again</button>;
  if (ai.state === "works") return <p>It answered a test question{ai.model ? ` (${ai.model})` : ""}. It writes the summaries, tags, briefs and answers.</p>;
  if (ai.state === null || ai.state === "testing") return <p className="ag-live" role="status"><i aria-hidden />Google accepts your key. Sending a test question, up to a minute…</p>;
  if (ai.state === "failed") return <><Problem>Google accepts your key, but the test question failed{ai.detail ? `: ${ai.detail}` : "."}</Problem>{again}</>;
  return (
    <>
      <Problem>{ai.state === "busy" ? "Your key is right, but Google's AI is overloaded at the moment. There is nothing to fix: test again later." : "Your key is right, but its free quota for today is used up. It resets at midnight Pacific time."} Notes are saved meanwhile, and the nightly job catches up.</Problem>
      {again}
      <details className="ag-help">
        <summary>Does this happen often?</summary>
        <p>Use a lighter model, which is busy less often and has its own quota: add a secret named <code>GEMINI_MODEL</code> in the same place as the key, with the name of a model from <ExtLink url="https://ai.google.dev/gemini-api/docs/models">Google&apos;s list ↗</ExtLink>. {APP_NAME} already falls back to <code>gemini-3.5-flash-lite</code> by itself.</p>
      </details>
    </>
  );
}

export default function SetupPage() {
  const { setup: s, checking, ai } = useSetup(true);
  const [password, setPassword] = useState("");
  // Back from Supabase or Google in another tab: look again.
  useEffect(() => {
    const f = () => { if (document.visibilityState === "visible") void checkSetup(); };
    document.addEventListener("visibilitychange", f);
    return () => document.removeEventListener("visibilitychange", f);
  }, []);
  const left = s ? openSteps(s) : 0;

  return (
    <main className="page pg">
      <PageHead title="Setup" sub={!s ? "Checking what is connected…" : left ? `${left} step${left === 1 ? "" : "s"} left. Each one ticks itself when it works.` : "Everything required is connected."}>
        <button type="button" className="hud-btn" disabled={checking} onClick={() => void checkSetup()}>{checking ? "Checking…" : "Check again"}</button>
      </PageHead>
      {!s ? <Loading /> : (
        <div className="stack setup-page">
          <section className="card ag-dr">
            <div className="card-h"><span className="lbl">Required</span></div>
            <ol className="ag-steps">
              <Step n={1} title="Your account" done><p>You are the owner, and nobody else can sign up.</p></Step>

              <Step n={2} title="Server functions" done={s.functions === true}>
                {s.functions ? <p>They answer.</p> : (
                  <>
                    <p>These do the work behind the app: saving, searching and answering. In the folder of this app, run:</p>
                    <div className="ag-key"><code>{CLI.functions}</code><Copy text={CLI.functions} name="Copy the command">Copy</Copy></div>
                    {s.functions === null && <Problem>The functions could not be checked. Try again in a minute, and look at the logs in Supabase if it stays like this.</Problem>}
                  </>
                )}
              </Step>

              <Step n={3} title="AI (Gemini)" done={s.gemini === "ok" && ai.state === "works"}>
                {s.gemini === "ok" ? <AiResult ai={ai} /> : (
                  <>
                    <p>It writes the summaries, tags, briefs and answers. Without it, notes are still saved and searchable.</p>
                    <p>Create a free key in <ExtLink url="https://aistudio.google.com/apikey">Google AI Studio ↗</ExtLink>. On the free plan, Google may use what you send to improve its products, and people may read it. Use a paid key for confidential client calls.</p>
                    <PasteSecret name="GEMINI_API_KEY" />
                    {s.gemini === "invalid" && <Problem>Google rejected the saved key. Copy it again, without spaces.</Problem>}
                    {s.gemini === "unknown" && <Problem>A key is saved, but Google didn&apos;t answer, so it is not checked yet.</Problem>}
                    {!s.functions && <p className="ag-meta">This can only be checked once the server functions answer.</p>}
                  </>
                )}
              </Step>

              <Step n={4} title="Scheduled jobs" done={s.jobs}>
                <p>{s.jobs ? `Set up by themselves: every night at 03:00 and Mondays at 08:00 (${TZ_LABEL}).` : "The address of your project is not saved yet. Sign out and in again."} {s.jobs && <Link href="/logs/">See the last runs</Link>}</p>
              </Step>
            </ol>
          </section>

          <section className="card ag-dr">
            <div className="card-h"><span className="lbl">Optional</span><span className="muted">Add them whenever you like</span></div>
            <ol className="ag-steps">
              <Step n={5} title="Fathom: calls arrive by themselves" done={s.fathom === "ok" && s.recorded}>
                {s.fathom === "ok" ? <p>{s.recorded ? "Recordings are arriving." : "The secret is saved. Record a 2-minute test call; this ticks when it arrives."}</p> : (
                  <>
                    <p>In Fathom, open Settings → API Access → Manage → Add Webhook. Use this address, and include the transcript, summary and action items.</p>
                    <Field name="Destination URL" value={`${SUPABASE_URL}/functions/v1/ingest?adapter=fathom`} copy={`${SUPABASE_URL}/functions/v1/ingest?adapter=fathom`} />
                    <p>Fathom then shows a secret that starts with <code>whsec_</code>.</p>
                    <PasteSecret name="FATHOM_WEBHOOK_SECRET" />
                    {s.fathom === "invalid" && <Problem>The saved value doesn&apos;t start with whsec_, so it is not the webhook secret.</Problem>}
                  </>
                )}
              </Step>

              <Step n={6} title="Automation password: for Grok bots, Zapier and scripts" done={s.ingest === "ok"}>
                {s.ingest === "ok" ? <p>Saved. Other tools send it with every note they add.</p> : (
                  <>
                    <p>Other tools need it to add notes to {APP_NAME}. Keep a copy in your password manager: Supabase won&apos;t show it again.</p>
                    {password ? <PasteSecret name="INGEST_SHARED_SECRET" value={password} /> : <button type="button" className="hud-btn sm" onClick={() => setPassword(newPassword())}>Create a password</button>}
                    {s.ingest === "invalid" && <Problem>The saved password is shorter than 16 characters, so it is ignored. Create a new one.</Problem>}
                  </>
                )}
              </Step>

              <Step n={7} title="Grok bots: your AI team" done={s.bots}>
                <p>{s.bots ? "A bot has connected." : "Do step 6 first, so the bots can save notes. The Agents page then takes you through the rest."}</p>
                <Link className="hud-btn sm" href="/agents/">Open Agents</Link>
              </Step>
            </ol>
          </section>
        </div>
      )}
    </main>
  );
}
