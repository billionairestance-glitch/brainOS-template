"use client";
import { APP_NAME, CHECKS, CLI, SECRET_KEY_USED } from "@/lib/config";
import { sb } from "@/lib/supabase";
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

/** The commands that build the database in a new project. */
export function InstallDatabase() {
  return (
    <>
      <p className="muted" style={{ margin: 0 }}>The project answers, but its database is still empty. In the folder of this app, run these one by one. If npx asks “Ok to proceed?”, type y.</p>
      <pre className="setup-cmd">{CLI.database.join("\n")}</pre>
      <p className="muted" style={{ margin: 0 }}>The third one only shows the plan: it should list 10 files. The last one builds the database. Then reload this page.</p>
    </>
  );
}

/** Signed in, but there is nothing here for this person. */
export function Blocked({ why }: { why: "taken" | "no-database" }) {
  return (
    <main className="login setup">
      <section className="hud-panel">
        <Logo size={120} />
        <h1 className="page-title" style={{ margin: 0, textAlign: "center" }}>{why === "taken" ? "This belongs to someone else" : "Set up the database first"}</h1>
        {why === "taken"
          ? <p className="muted" style={{ margin: 0, textAlign: "center" }}>{APP_NAME} is made for one person, and another account is already its owner.</p>
          : <InstallDatabase />}
        <button type="button" className="hud-btn" onClick={() => void sb().auth.signOut()}>Sign out</button>
      </section>
    </main>
  );
}
