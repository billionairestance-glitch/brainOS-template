"use client";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState, type ReactNode } from "react";
import { CONFIGURED } from "@/lib/config";
import { claim } from "@/lib/owner";
import { sb } from "@/lib/supabase";
import { syncSettings } from "@/lib/syncSettings";
import { BrainProvider } from "@/lib/brain/BrainProvider";
import { Toasts } from "./hud/Toasts";
import { NoteSheet } from "./hud/NoteSheet";
import { CaptureDrawer } from "./hud/Capture";
import { Boot } from "./hud/fx/Boot";
import { AppShell } from "./hud/Header";
import { Blocked, SetupScreen } from "./SetupScreen";

/** Without its settings the app can't reach a database, so it explains what to fill in instead. */
export function Providers({ children }: { children: ReactNode }) {
  return CONFIGURED ? <AuthGate>{children}</AuthGate> : <div className="hud-root"><SetupScreen /></div>;
}

/** Auth gate: signed out → /login/. Signed in → BrainProvider (owner-scoped data via RLS). */
function AuthGate({ children }: { children: ReactNode }) {
  const [state, setState] = useState<"checking" | "in" | "out">("checking");
  const [seat, setSeat] = useState<Awaited<ReturnType<typeof claim>> | null>(null);
  const path = usePathname();
  const router = useRouter();
  const onLogin = path?.startsWith("/login");

  useEffect(() => {
    const db = sb();
    let alive = true;
    db.auth.getSession().then(({ data }) => alive && setState(data.session ? "in" : "out"));
    const { data: sub } = db.auth.onAuthStateChange((_e, session) => setState(session ? "in" : "out"));
    return () => {
      alive = false;
      sub.subscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    if (state === "out" && !onLogin) router.replace("/login/");
    if (state === "in" && onLogin && seat) router.replace(seat === "claimed" ? "/setup/" : "/");
  }, [state, onLogin, router, seat]);

  useEffect(() => {
    if (state !== "in") return;
    let alive = true;
    void claim().then(async (s) => {
      if (s === "claimed" || s === "owner") void syncSettings();
      if (alive) setSeat(s);
    });
    return () => { alive = false; setSeat(null); };
  }, [state]);

  if (state === "in" && (seat === "taken" || seat === "no-database")) return <div className="hud-root"><Blocked why={seat} /></div>;

  if (onLogin) return <div className="hud-root">{children}</div>;
  if (state !== "in" || !seat)
    return (
      <div className="hud-root login" aria-busy="true">
        <p className="micro">{state === "out" ? "Redirecting to sign-in…" : "Authenticating…"}</p>
      </div>
    );
  return (
    <BrainProvider>
      <Boot>
        <div className="hud-root"><AppShell>{children}</AppShell></div>
      </Boot>
      <Toasts />
      <NoteSheet />
      <CaptureDrawer />
    </BrainProvider>
  );
}
