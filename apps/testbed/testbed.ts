// Runs our addons out of the game, in a simulated Forever client, and says
// what went wrong. Usage, from apps/testbed:
//
//   bun testbed.ts latest                   is the simulator the newest there is? Before any larger piece of work
//   bun testbed.ts setup                    the simulator and the game's own interface code, once and after a patch
//   bun testbed.ts checks                   does the simulated client do what the real one was seen to do?
//   bun testbed.ts run <scenario>           a scenario (scenarios/) from start to end, and a picture of how it ended
//   bun testbed.ts open [scenario]          the same in a window, to use by hand
//
//   --addon <folder>   an addon to load (again for more; Road to Sixty if none is named)
//   --size 1920x1080   the picture's or the window's
//   --out <file.png>   where the picture goes
//   --lane <name>      a folder of its own for the run, so that several can go at once
//   --part <n>         for a scenario in parts (everywhere), or one that makes up what it does (monkey: the seed)
//
// The simulator (github.com/Osso/wow-ui-sim, GPL-3.0) is a program of its own, fetched and checked, never part of this
// repo; nor is anything it takes from the game. TESTBED_HOME says where they are kept, and TESTBED_SIM names a folder
// with a wow-sim.exe built by hand, to try a fix in it (its version.txt says from which version). It needs the game installed.
import { cp, mkdir, rm, symlink, writeFile } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";

const SIM = {
  version: "v0.1.43",
  file: "wow-ui-sim-v0.1.43-forever-windows-x86_64",
  sha256: "158b08532045dda339aa6d839f0c6ccb246d864aab6d745cb051fd427bf41e64",
};
const HERE = import.meta.dir;
const HOME = process.env.TESTBED_HOME ?? join(process.env.LOCALAPPDATA ?? join(process.env.HOME ?? ".", ".cache"), "road-to-sixty-testbed");
const BIN = process.env.TESTBED_SIM ?? join(HOME, "sim", SIM.file);

const words: string[] = [], options: Record<string, string[]> = {};
for (let i = 2; i < Bun.argv.length; i++) {
  const word = Bun.argv[i]!;
  if (word.startsWith("--")) (options[word.slice(2)] ??= []).push(Bun.argv[++i] ?? "");
  else words.push(word);
}
const [command, name] = words;
const RUN = options.lane ? join(HOME, "lanes", basename(options.lane[0]!)) : HOME;

// The version in use, and the newest released. That is asked for once a day at most, unless `now`, and nothing waits long
// for it or fails by it: without an answer it is undefined.
async function versions(now = false): Promise<{ used: string; newest?: string }> {
  const own = Bun.file(join(BIN, "version.txt")), kept = Bun.file(join(HOME, "newest.json"));
  const used = process.env.TESTBED_SIM ? ((await own.exists()) ? (await own.text()).trim() : "unknown") : SIM.version;
  const last = await kept.json().catch(() => undefined) as { asked: number; newest: string } | undefined;
  if (!now && last && Date.now() - last.asked < 24 * 3600_000) return { used, newest: last.newest };
  try {
    const answer = await fetch("https://api.github.com/repos/Osso/wow-ui-sim/releases/latest", { signal: AbortSignal.timeout(now ? 20_000 : 3_000) });
    const newest = answer.ok ? ((await answer.json()) as { tag_name?: string }).tag_name : undefined;
    if (newest) await Bun.write(kept, JSON.stringify({ asked: Date.now(), newest }));
    return { used, newest };
  } catch {
    return { used };
  }
}

async function latest(): Promise<boolean> {
  const { used, newest } = await versions(true);
  if (!newest) throw new Error("the newest version of the simulator could not be asked for: try again, or look at github.com/Osso/wow-ui-sim/releases");
  const good = used === newest && SIM.version === newest;
  console.log(`In use: ${used}${process.env.TESTBED_SIM ? `, our own build in ${BIN}` : ""}. Named in testbed.ts: ${SIM.version}. Newest: ${newest}.`);
  console.log(good ? "The simulator is the newest." : "BEHIND: bring it up to date first (AGENTS.md, \"A new version of the simulator\").");
  return good;
}

async function setup() {
  await mkdir(join(HOME, "sim"), { recursive: true });
  if (!(await Bun.file(join(BIN, "wow-sim.exe")).exists())) {
    const zip = join(HOME, `${SIM.file}.zip`);
    const answer = await fetch(`https://github.com/Osso/wow-ui-sim/releases/download/${SIM.version}/${SIM.file}.zip`);
    if (!answer.ok) throw new Error(`the simulator: ${answer.status}`);
    const data = new Uint8Array(await answer.arrayBuffer()), sum = new Bun.CryptoHasher("sha256").update(data).digest("hex");
    if (sum !== SIM.sha256) throw new Error(`the simulator's file is not the one expected (${sum})`);
    await Bun.write(zip, data);
    const out = Bun.spawnSync(["tar", "-xf", zip, "-C", join(HOME, "sim")], { stderr: "inherit" });
    if (out.exitCode !== 0) throw new Error("the simulator's file could not be unpacked");
    await rm(zip);
  }
  console.log("Taking the interface code from the installed game (a minute or two)...");
  const sync = Bun.spawnSync([join(BIN, "wow-cli.exe"), "casc", "--allow-ui-version-mismatch", "sync-blizzard-ui"], { stdout: "ignore", stderr: "pipe" });
  const last = sync.stderr.toString().trim().split("\n").at(-1) ?? "";
  if (sync.exitCode !== 0) throw new Error(last);
  console.log(last.replace(/ to .*?AddOns/, ""));
}

// The simulator is made for one build of the game, and the installed one may be newer. Its documentation, which came with
// the interface code, lists every enum there is: the harness adds those the simulator lacks.
async function enums(): Promise<string> {
  const folder = join(process.env.LOCALAPPDATA ?? "", "wow-ui-sim/blizzard-ui/wowforever/AddOns/Blizzard_APIDocumentationGenerated"), out: string[] = [];
  for (const file of new Bun.Glob("*.lua").scanSync(folder)) {
    const text = await Bun.file(join(folder, file)).text();
    for (const [, name, fields] of text.matchAll(/Name = "(\w+)",\s*Type = "Enumeration",[\s\S]*?Fields =\s*\{([\s\S]*?)\n\t\t\t\},/g)) {
      const values = [...fields!.matchAll(/Name = "(\w+)", Type = "\w+", EnumValue = (-?\d+)/g)].map(([, field, value]) => `${field} = ${value}`);
      if (values.length > 0) out.push(`Add("${name}", { ${values.join(", ")} })`);
    }
  }
  if (out.length === 0) throw new Error("the game's enums were not found: run setup");
  return `-- Written by testbed.ts from the installed game's documentation.\nlocal function Add(name, values)\n    if not Enum[name] then Enum[name] = values return end\n    for field, value in pairs(values) do if Enum[name][field] == nil then Enum[name][field] = value end end\nend\n${out.join("\n")}\n`;
}

// The addons of one run: ours first ("!" sorts before letters), then those asked for, as links to their own folders.
async function addons(scenario: string): Promise<{ folder: string; names: string[] }> {
  const folder = join(RUN, "addons");
  await rm(folder, { recursive: true, force: true });          // (links go, not what they point at)
  const own = join(folder, "!Testbed");
  await cp(join(HERE, "harness"), own, { recursive: true });
  const wanted = (options.addon ?? [join(HERE, "../addon/RoadToSixty")]).map((f) => resolve(f)), names = wanted.map((f) => basename(f));
  await cp(join(HERE, "scenarios", `${scenario}.lua`), join(own, "Scenario.lua"));
  const text = await Bun.file(join(own, "Scenario.lua")).text();
  await writeFile(join(own, "Scenario.lua"), text.replace(/^return function/m, "Testbed.Scenario = function"));
  await writeFile(join(own, "Mode.lua"), `Testbed.addon = ${JSON.stringify(names[0])}\nTestbed.byHand = ${command === "open"}\nTestbed.unstopped = ${/^-- unstopped/m.test(text)}\nTestbed.part = ${Number(options.part?.[0] ?? 1)}\n`);
  await writeFile(join(own, "Run.lua"), `Testbed.World.Stand(0, -8914, -133, 0)\nTestbed.Drive.Start(${JSON.stringify(scenario)}, Testbed.Scenario)\n`);
  await writeFile(join(own, "Enums.lua"), await enums());
  await writeFile(join(own, "!Testbed.toc"), `## Interface: 16001\n## Title: Test bed\n\n${["Testbed", "Mode", "Enums", "Maps", "World", "Rules", "Drive", "Land", "Scenario", "Run"].map((f) => `${f}.lua`).join("\n")}\n`);
  for (const from of [join(HERE, "RoadToSixty_Checks"), ...wanted]) {
    const tocs = ["", "_Forever"].map((client) => Bun.file(join(from, `${basename(from)}${client}.toc`)).exists());
    if (!(await Promise.all(tocs)).includes(true)) throw new Error(`${from} is not an addon's folder`);
    await symlink(from, join(folder, basename(from)), "junction");
  }
  return { folder, names };
}

type Result = { said: { kind: string; text: string }[]; errors: { message: string; count: number }[]; exit: number };
async function sim(scenario: string, args: string[]): Promise<Result> {
  const { folder, names } = await addons(scenario), wtf = join(RUN, "wtf");
  await rm(wtf, { recursive: true, force: true });
  await mkdir(wtf, { recursive: true });
  // (on, whatever the game's own list for the character says: it remembers one switched off long ago)
  await writeFile(join(wtf, "AddOns.txt"), ["!Testbed", "RoadToSixty_Checks", ...names].map((n) => `${n}: enabled\n`).join(""));
  // --no-saved-vars: it would read the real character's from the game's folder, which name other players.
  // Its log goes to files, so it can be read while its window is still open.
  const logs = [join(RUN, "last.log"), join(RUN, "last-out.log")] as const;
  for (const log of logs) await writeFile(log, "");
  const run = Bun.spawn([join(BIN, "wow-sim.exe"), "--allow-ui-version-mismatch", "--no-saved-vars", "--addons-path", folder, "--session-wtf-path", wtf, ...args], {
    stdout: Bun.file(logs[1]), stderr: Bun.file(logs[0]), env: { ...process.env, WOW_SIM_NO_SOUND: "1" },
  });
  for (const signal of ["SIGINT", "SIGTERM", "SIGBREAK"] as const) process.on(signal, () => (run.kill(), process.exit(1)));
  const exit = await run.exited, all = (await Promise.all(logs.map((log) => Bun.file(log).text()))).join("\n");
  const said = new Map<string, { kind: string; text: string }>();
  for (const [, kind, text] of all.matchAll(/TESTBED\|(\w+)\|(.*?)\|END/g)) said.set(`${kind}${text}`, { kind: kind!, text: text! });
  const errors = new Map<string, number>();
  for (const [, message] of all.matchAll(/Lua Error: (.*?)(?="|\n|$)/gi)) {
    const first = message!.split("\\n")[0]!.replace(/^Lua Error: /, "");      // (the log has each twice, once with this before it)
    if (!first.includes("TESTBED|")) errors.set(first, (errors.get(first) ?? 0) + 1);
  }
  return { said: [...said.values()], errors: [...errors].map(([message, count]) => ({ message, count })), exit };
}

const secondsOf = async (scenario: string) => {
  const file = Bun.file(join(HERE, "scenarios", `${scenario}.lua`));
  if (!(await file.exists())) throw new Error(`no scenario ${scenario}: ${[...new Bun.Glob("*.lua").scanSync(join(HERE, "scenarios"))].map((f) => f.slice(0, -4)).join(", ")}`);
  return Number(/^-- seconds: (\d+)/.exec(await file.text())?.[1] ?? 5);
};

async function checks(): Promise<boolean> {
  const picture = join(HOME, "shots", "checks.png");      // (only a run that draws gives the scenario its frames)
  await mkdir(dirname(picture), { recursive: true });
  const { said } = await sim("checks", ["--delay", String((await secondsOf("checks")) * 1000), "screenshot", "--png", "--width", "640", "--height", "360", "-o", picture]);
  const want = (await Bun.file(join(HERE, "client.json")).json()).rows as Record<string, string>;
  const got = new Map(said.filter((s) => s.kind === "check").map((s) => s.text.split(" = ") as [string, string]));
  if (said.some((s) => s.kind === "blocked" && s.text.startsWith("ReloadUI"))) got.set("ReloadUI from a timer is refused", "true");
  let bad = 0;
  for (const [row, answer] of Object.entries({ ...want, "ReloadUI from a timer is refused": "true" })) {
    const right = got.get(row) === answer;
    if (!right) bad++;
    console.log(`${right ? "  ok" : "GAP "}  ${row}: ${got.get(row) ?? "no answer"}${right ? "" : `, the game: ${answer}`}`);
  }
  const others = [...got].filter(([row]) => !(row in want) && !row.startsWith("ReloadUI"));
  console.log(`\nNot yet seen in the game, so not judged:\n${others.map(([row, answer]) => `      ${row}: ${answer}`).join("\n")}`);
  console.log(`\n${bad === 0 ? "The simulated client does all that the real one was seen to do." : `${bad} differ from the real client.`}`);
  return bad === 0;
}

async function run(scenario: string): Promise<boolean> {
  const [width, height] = (options.size?.[0] ?? "1920x1080").split("x"), out = resolve(options.out?.[0] ?? join(HOME, "shots", `${scenario}.png`));
  await mkdir(dirname(out), { recursive: true });
  const { said, errors, exit } = await sim(scenario, ["--delay", String((await secondsOf(scenario)) * 1000), "screenshot", "--png", "--width", width!, "--height", height!, "-o", out]);
  for (const { kind, text } of said) if (kind !== "check") console.log(`${kind}: ${text}`);
  for (const { message, count } of errors) console.log(`error (${count}): ${message}`);
  const good = exit === 0 && errors.length === 0 && said.some((s) => s.kind === "done") && !said.some((s) => s.kind === "failed" || s.kind === "blocked");
  console.log(`${good ? "Passed" : "FAILED"}: ${scenario}. Picture: ${out}`);
  if (!said.some((s) => s.kind === "done" || s.kind === "failed")) console.log("It did not get to its end: give it more seconds in its first line.");
  return good;
}

try {
  if (command === "checks" || command === "run" || command === "open") {
    const { used, newest } = await versions();
    if (newest && used !== newest) console.log(`note: the simulator is ${used}, and ${newest} is out (bun testbed.ts latest)`);
  }
  if (command === "latest") process.exitCode = (await latest()) ? 0 : 1;
  else if (command === "setup") await setup();
  else if (!(await Bun.file(join(BIN, "wow-sim.exe")).exists())) throw new Error("run `bun testbed.ts setup` first");
  else if (command === "checks") process.exitCode = (await checks()) ? 0 : 1;
  else if (command === "run" && name) process.exitCode = (await run(name)) ? 0 : 1;
  else if (command === "open") {
    await secondsOf(name ?? "map");      // (says so if there is no such scenario)
    console.log("Starting: the window takes about half a minute to be ready. It is yours once the scenario has played; close it to end.");
    const r = await sim(name ?? "map", options.size ? ["--window-size", options.size[0]!] : []);
    for (const { message, count } of r.errors) console.log(`error (${count}): ${message}`);
  } else throw new Error("say what to do: latest, setup, checks, run <scenario> or open [scenario]");
} catch (e) {
  console.error((e as Error).message);
  process.exitCode = 1;
}
