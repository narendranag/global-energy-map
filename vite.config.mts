import { defineConfig } from "vite";
import vinext from "vinext";
import { cloudflare } from "@cloudflare/vite-plugin";
import { staticAssetsAdapter } from "@vinext/cloudflare/cache/static-assets-adapter";

// vinext: Next.js on Vite, run in workerd by the Cloudflare Vite plugin (reads cloudflare.config.ts).
// Every page is prerendered at build time and served read-only from Workers Static Assets; nothing
// revalidates. Never add a page that reads the filesystem or revalidates at request time.
// staticAssetsAdapter()'s return type declares `options` as possibly undefined, which vinext's own
// descriptor type refuses under this repo's exactOptionalPropertyTypes. Its runtime value is correct.
type CdnAdapter = NonNullable<NonNullable<NonNullable<Parameters<typeof vinext>[0]>["cache"]>["cdn"]>;
const cdn = staticAssetsAdapter() as unknown as CdnAdapter;

export default defineConfig({
  plugins: [
    vinext({
      cache: { cdn },
      prerender: { routes: "*" },
    }),
    cloudflare({
      viteEnvironment: {
        name: "rsc",
        childEnvironments: ["ssr"],
      },
    }),
  ],
});
