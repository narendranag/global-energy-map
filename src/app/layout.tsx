import type { Metadata } from "next";
import { GoogleTagManager } from "@/components/analytics/GoogleTagManager";
import { AppErrorBoundary } from "@/components/errors/AppErrorBoundary";
import { GlobalErrorListener } from "@/components/errors/GlobalErrorListener";
import { AUTHOR_NAME, AUTHOR_URL, PRACTICE_NAME } from "@/components/ui/provenance";
// Geist, self-hosted from the bundle: vinext's next/font/google would load it from Google at
// runtime, a third-party host the privacy notice does not list.
import "@fontsource-variable/geist";
import "@fontsource-variable/geist-mono";
import "./globals.css";

const SITE_NAME = "Global Energy Map";
const SITE_DESCRIPTION =
  "Who loses supply when a chokepoint closes or a pipeline is cut? An open, inspectable model of oil and gas dependency: pick a disruption and see which importers, exporters, refineries and LNG terminals are exposed — over a map of the infrastructure and trade it is computed from.";

export const metadata: Metadata = {
  metadataBase: new URL("https://energymap.marain.space"),
  title: { default: SITE_NAME, template: `%s · ${SITE_NAME}` },
  description: SITE_DESCRIPTION,
  authors: [{ name: AUTHOR_NAME, url: AUTHOR_URL }],
  creator: AUTHOR_NAME,
  publisher: PRACTICE_NAME,
  openGraph: {
    type: "website",
    siteName: SITE_NAME,
    title: SITE_NAME,
    description: SITE_DESCRIPTION,
    url: "/",
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" className="h-full antialiased">
      <body className="flex min-h-full flex-col font-sans text-ink">
        <AppErrorBoundary>{children}</AppErrorBoundary>
        <GlobalErrorListener />
        {/* Google Analytics 4 through Tag Manager, production host only; see
            analytics.yaml and docs/legal/privacy.md. */}
        <GoogleTagManager />
      </body>
    </html>
  );
}
