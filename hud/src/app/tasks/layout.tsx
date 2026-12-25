import type { Metadata } from "next";
import { APP_NAME } from "@/lib/config";

export const metadata: Metadata = { title: `${APP_NAME} · Tasks & projects` };

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
