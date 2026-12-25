"use client";
import { APP_NAME, CHECKS, SECRET_KEY_USED } from "@/lib/config";
import { Logo } from "./hud/Logo";

/** Shown instead of the app until brain.config.ts has what it needs. Nothing is loaded and nobody can sign in yet. */
export function SetupScreen() {
  return (
    <main className="login setup">
      <section className="hud-panel">
        <Logo size={120} />
        <div style={{ textAlign: "center" }}>
          <h1 className="page-title" style={{ margin: 0 }}>{APP_NAME} is not set up yet</h1>
          <p className="muted" style={{ margin: "6px 0 0" }}>Connect it to your own Supabase project to start.</p>
        </div>
        {SECRET_KEY_USED && (
          <p className="c-err" role="alert">
            brain.config.ts contains a secret key, which gives full access to your data. Remove it now. If this code or site was ever published, also replace the key in Supabase under Project Settings → API Keys.
          </p>
        )}
        <ul className="setup-list">
          {CHECKS.map((c) => (
            <li key={c.name} className={c.ok ? "ok" : ""}>
              <span aria-hidden>{c.ok ? "✓" : "○"}</span>
              <div><code>{c.name}</code><small>{c.ok ? "Ready" : c.hint}</small></div>
            </li>
          ))}
        </ul>
        <ol className="setup-steps">
          <li>Create a project at <a href="https://supabase.com/dashboard" target="_blank" rel="noreferrer">supabase.com</a> and follow the setup steps in README.md.</li>
          <li>Open <code>hud/brain.config.ts</code> and fill in the settings above.</li>
          <li>Restart the app, or publish it again if it is online.</li>
        </ol>
      </section>
    </main>
  );
}
