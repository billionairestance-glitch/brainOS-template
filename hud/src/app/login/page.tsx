"use client";
import { useEffect, useState, type FormEvent } from "react";
import { BASE_PATH, sb } from "@/lib/supabase";
import { Logo } from "@/components/hud/Logo";
import { InstallDatabase } from "@/components/SetupScreen";
import { APP_NAME, DASHBOARD } from "@/lib/config";
import { door, type Door } from "@/lib/owner";

const MIN = 10;

/** Supabase email + password. A new copy has no owner yet: then this page creates that one account. */
export default function LoginPage() {
  const [mode, setMode] = useState<Door | null>(null);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [sent, setSent] = useState(false);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let alive = true;
    void door().then((d) => { if (alive) setMode(d); });
    return () => { alive = false; };
  }, []);
  const create = mode === "create" && !sent;

  async function submit(e: FormEvent) {
    e.preventDefault();
    setErr(null);
    if (create && password.length < MIN) return setErr(`Use at least ${MIN} characters for the password.`);
    setBusy(true);
    if (create) {
      const { data, error } = await sb().auth.signUp({ email, password, options: { emailRedirectTo: `${location.origin}${BASE_PATH}/` } });
      if (error) setErr(/not authorized/i.test(error.message) ? "Supabase can't send email to this address yet. Use the email of the Supabase account that owns this project, or add the user by hand (see below)." : error.message);
      else if (!data.session) setSent(true);
    } else {
      const { error } = await sb().auth.signInWithPassword({ email, password });
      if (error) setErr(error.message);
    }
    setBusy(false);
  }

  return (
    <main className="login setup">
      {mode === "no-database" ? (
        <section className="hud-panel">
          <Logo size={120} />
          <h1 className="page-title" style={{ margin: 0, textAlign: "center" }}>Set up the database first</h1>
          <InstallDatabase />
        </section>
      ) : (
        <form onSubmit={submit} autoComplete="on" className="hud-panel">
          <Logo busy={busy} size={create ? 120 : 200} />
          <div style={{ textAlign: "center" }}>
            <h1 className="page-title" style={{ margin: 0 }}>{create ? "Create your account" : APP_NAME}</h1>
            <p className="muted" style={{ margin: "4px 0 0" }}>{create ? `The first account becomes the owner of ${APP_NAME}. After that, sign-ups close.` : sent ? "Confirm your email, then sign in." : "Sign in to continue."}</p>
          </div>
          {sent && <p className="setup-note" role="status">We sent a link to <b>{email}</b>. Open it on this computer while the app is running, then sign in here. If the link opens a page that doesn&apos;t load, your address is still confirmed.</p>}
          {mode === "offline" && <p className="c-err" role="alert" style={{ margin: 0 }}>Your Supabase project doesn&apos;t answer. Check the address in brain.config.ts, and that the project is not paused.</p>}
          <label className="field">
            <span className="micro">Email</span>
            <input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
          </label>
          <label className="field">
            <span className="micro">Password</span>
            <input type="password" autoComplete={create ? "new-password" : "current-password"} required value={password} onChange={(e) => setPassword(e.target.value)} />
          </label>
          <button className="hud-btn pri" disabled={busy || mode === null}>{create ? (busy ? "Creating…" : "Create account") : busy ? "Signing in…" : "Sign in"}</button>
          <p className="c-err" role="alert" style={{ minHeight: 20, margin: 0 }}>{err}</p>
          {(create || sent) && (
            <details className="setup-help">
              <summary>No email arrived?</summary>
              <p>Supabase&apos;s own mail service only writes to members of your Supabase team, and only twice an hour. Use the email of the Supabase account that owns this project, or open <a href={DASHBOARD.users} target="_blank" rel="noreferrer">Users in Supabase</a>, choose Add user, tick Auto Confirm User, and sign in here.</p>
              {sent && <button type="button" className="hud-btn" onClick={() => setSent(false)}>Use another email</button>}
            </details>
          )}
        </form>
      )}
    </main>
  );
}
