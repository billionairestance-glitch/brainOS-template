"use client";
import { useState, type ReactNode } from "react";

/** Delete, with a second step that says what goes. `option` = a choice inside that step, ticked from the start. */
export function Delete({ what, children, option, onDelete }: { what: string; children: ReactNode; option?: string | null; onDelete: (withOption: boolean) => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const [also, setAlso] = useState(true);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  async function go() {
    setBusy(true);
    setErr("");
    try { await onDelete(!!option && also); }
    catch (e) { setBusy(false); setErr(e instanceof Error ? e.message : String(e)); }
  }
  if (!open) return <button type="button" className="hud-btn ghost del-btn" onClick={() => setOpen(true)}>Delete {what}</button>;
  return (
    <div className="del-box" role="group" aria-label={`Delete ${what}`}>
      <p>{children} This can&apos;t be undone.</p>
      {option && <label className="inline check"><input type="checkbox" className="chk" checked={also} onChange={(e) => setAlso(e.target.checked)} /> {option}</label>}
      <div className="frow">
        <button type="button" className="hud-btn danger" disabled={busy} autoFocus onClick={() => void go()}>{busy ? "Deleting…" : `Delete ${what}`}</button>
        <button type="button" className="hud-btn" disabled={busy} onClick={() => setOpen(false)}>Keep it</button>
      </div>
      {err && <p className="c-err" role="alert">{err}</p>}
    </div>
  );
}
