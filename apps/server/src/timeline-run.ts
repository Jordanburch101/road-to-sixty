// One night's world timeline (timeline.ts starts it). By hand, with the
// server's settings: bun src/timeline-run.ts
import { setPriority } from "node:os";
import { config } from "./config";
import { client } from "./db";
import { publishTimeline } from "./timeline";

// After everything else on the machine: no one waits for this.
setPriority(19);
await publishTimeline();
await client.end();
// The monitor raises the alarm when a night passes without this.
if (config.timeline.heartbeat) await fetch(config.timeline.heartbeat).catch((e) => console.error("timeline: the monitor couldn't be told:", e));
