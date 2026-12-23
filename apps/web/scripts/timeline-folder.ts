// Writes trails as a night of the world timeline into a folder, the files
// the server's nightly job publishes, for the page to read while working on it.
import { rm } from "node:fs/promises";
import { type Trail, timelineFiles } from "@road-to-sixty/map/timeline";

// until: the last moment shown, in Unix seconds.
export async function writeTimeline(folder: string, trails: Trail[], until: number, simulated = 0) {
  const files = timelineFiles(until), build = `${new Date(until * 1000).toISOString().slice(0, 10)}-00000000`;
  for (const t of trails) files.add(t);
  const { light, home, patches } = files.done();
  await rm(folder, { recursive: true, force: true });
  let bytes = 0, first = 0, small = 0, most = 0;
  const mark = (text: string) => text.replace('"simulated":0', `"simulated":${simulated}`);
  for (const [name, text] of [["light", mark(light)] as const, ["home", mark(home)] as const, ...patches]) {
    const data = Bun.gzipSync(text);
    bytes += data.length;
    if (name === "light") first = data.length;
    else if (name === "home") small = data.length;
    else most = Math.max(most, data.length);
    await Bun.write(`${folder}/${build}/${name}.json.gz`, data);
  }
  await Bun.write(`${folder}/latest.json`, JSON.stringify({ build, made: new Date().toISOString(), patches: [...patches.keys()].sort() }));
  const mb = (n: number) => (n / 1e6).toFixed(1);
  console.log(`${files.count} characters (${simulated} simulated): ${mb(first)} MB first, then ${patches.size} patches, ${mb(bytes - first - small)} MB, at most ${mb(most)} MB each; ${mb(small)} MB for the home page`);
}
