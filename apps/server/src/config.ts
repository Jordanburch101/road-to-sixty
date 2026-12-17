// Settings from the environment; .env.example lists them. Bun reads .env,
// and .env.test under bun test.

function env(name: string, fallback?: string): string {
  const value = process.env[name] || fallback;
  if (value === undefined) throw new Error(`${name} is not set`);
  return value;
}

// The daily clean-up: "dry" only logs what it would delete, so a deploy
// never deletes anything until someone has read that log and set "on".
export function pruneMode(value: string | undefined): "dry" | "on" | "off" {
  const mode = value || "dry";
  if (mode !== "dry" && mode !== "on" && mode !== "off") throw new Error(`PRUNE must be dry, on or off, not ${mode}`);
  return mode;
}

// The world timeline (timeline.ts): nothing is published until someone sets
// "on", with the app's switch out and the Privacy page saying so.
export function timelineMode(value: string | undefined): "on" | "off" {
  const mode = value || "off";
  if (mode !== "on" && mode !== "off") throw new Error(`TIMELINE must be on or off, not ${mode}`);
  return mode;
}
const timeline = timelineMode(process.env.TIMELINE);
// Asked for only when it is on, so a server without a public bucket still starts.
const timelineEnv = (name: string) => (timeline === "on" ? env(name) : (process.env[name] ?? ""));

export const config = {
  port: Number(env("PORT", "3000")),
  databaseUrl: env("DATABASE_URL"),
  s3: {
    endpoint: env("S3_ENDPOINT"),
    bucket: env("S3_BUCKET"),
    accessKeyId: env("S3_ACCESS_KEY_ID"),
    secretAccessKey: env("S3_SECRET_ACCESS_KEY"),
  },
  auth: {
    // The server's own address, which Battle.net returns players to.
    url: env("BETTER_AUTH_URL"),
    secret: env("BETTER_AUTH_SECRET"),
    // Keys the hash of each Battle.net account ID. Never change it: every
    // player would come back as a new account.
    accountHashKey: env("ACCOUNT_HASH_KEY"),
  },
  battlenet: {
    url: env("BATTLENET_URL", "https://oauth.battle.net"),
    clientId: env("BATTLENET_CLIENT_ID"),
    clientSecret: env("BATTLENET_CLIENT_SECRET"),
  },
  prune: pruneMode(process.env.PRUNE),
  timeline: {
    mode: timeline,
    // A public bucket for nothing else, with keys of its own.
    s3: {
      endpoint: process.env.TIMELINE_S3_ENDPOINT || env("S3_ENDPOINT"),
      bucket: timelineEnv("TIMELINE_S3_BUCKET"),
      accessKeyId: timelineEnv("TIMELINE_S3_ACCESS_KEY_ID"),
      secretAccessKey: timelineEnv("TIMELINE_S3_SECRET_ACCESS_KEY"),
    },
    heartbeat: process.env.TIMELINE_HEARTBEAT || null,
  },
  lua51: env("LUA51", "lua5.1"),
  luaDir: env("LUA_DIR", `${import.meta.dir}/../../addon/RoadToSixty`),
};
