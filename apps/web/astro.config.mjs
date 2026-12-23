import react from "@astrojs/react";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "astro/config";

// Static pages only: the site has no server. The address is a build setting:
// the server's build settings (a Docker build arg), or .env locally (which this file doesn't get on its
// own, unlike the pages).
try {
  process.loadEnvFile();
} catch {}
if (!URL.canParse(process.env.PUBLIC_SITE_URL ?? "")) throw new Error("PUBLIC_SITE_URL isn't set: see apps/web/.env.example");

// The map pages are kept out of src/pages, as a build must not have them
// before they may be public: the timeline only where its files' address is
// set, and one character's journey only while working on it.
const { PUBLIC_TIMELINE, PUBLIC_MAP_ART } = process.env;
const maps = {
  name: "maps",
  hooks: {
    "astro:config:setup": ({ command, injectRoute }) => {
      const dev = command === "dev";
      for (const url of [PUBLIC_TIMELINE, PUBLIC_MAP_ART]) {
        if (!dev && PUBLIC_TIMELINE && !URL.canParse(url ?? "")) throw new Error("PUBLIC_TIMELINE and PUBLIC_MAP_ART must both be full addresses: see apps/web/.env.example");
      }
      if (dev || PUBLIC_TIMELINE) injectRoute({ pattern: "/timeline", entrypoint: "./src/views/timeline.astro" });
      if (dev) injectRoute({ pattern: "/map", entrypoint: "./src/views/map.astro" });
    },
  },
};

export default defineConfig({
  site: process.env.PUBLIC_SITE_URL,
  output: "static",
  integrations: [react(), maps],
  // (the map's art is tens of thousands of pictures: watched for changes, they held the dev server's first page up for minutes)
  vite: { plugins: [tailwindcss()], server: { watch: { ignored: ["**/public/map/**"] } } },
});
