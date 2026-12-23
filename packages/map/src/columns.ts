// The timeline's roads as they are sent: what is known of each character as
// JSON, then every step of every road in three columns, all the times first,
// then north, then west. Alike numbers lie together so, and the file is some
// two fifths smaller zipped than with the steps as text, and read without
// making tens of thousands of strings. (timeline.ts writes it, crowd.ts reads it.)
//
// The JSON's length in bytes (32 bits, low byte first), the JSON, and the columns: each number with its
// sign in its lowest bit, seven bits a byte, the high bit set where more follows. A run has n, how many steps it takes of
// each column, in the order the runs come.
export type Steps = { t: Int32Array; x: Int32Array; y: Int32Array };

// (its own types, as the server reads this file by stricter rules than crowd.ts keeps)
type Sent = { characters: { p: { d?: string; n?: number }[] }[]; steps?: Steps };
type Text = { characters: { p: { d: string }[] }[] };
export function packed<T extends Text>(saved: T): Uint8Array<ArrayBuffer> {
  const columns: [number[], number[], number[]] = [[], [], []];
  const characters = saved.characters.map((c) => ({
    ...c,
    p: c.p.map(({ d, ...run }) => {
      const steps = d ? d.split(";") : [];
      for (const step of steps) step.split(",").forEach((v, k) => {
        let n = Number(v);
        for (n = n < 0 ? -n * 2 - 1 : n * 2; n > 127; n = Math.floor(n / 128)) columns[k]!.push((n % 128) + 128);
        columns[k]!.push(n);
      });
      return { ...run, n: steps.length };
    }),
  }));
  const head = new TextEncoder().encode(JSON.stringify({ ...saved, characters }));
  const out = new Uint8Array(4 + head.length + columns[0].length + columns[1].length + columns[2].length);
  new DataView(out.buffer).setUint32(0, head.length, true);
  out.set(head, 4);
  let at = 4 + head.length;
  for (const column of columns) {
    out.set(column, at);
    at += column.length;
  }
  return out;
}

export function unpacked<T extends Sent>(bytes: Uint8Array): T {
  const long = new DataView(bytes.buffer, bytes.byteOffset).getUint32(0, true);
  const saved = JSON.parse(new TextDecoder().decode(bytes.subarray(4, 4 + long))) as T;
  const many = saved.characters.reduce((sum, c) => sum + c.p.reduce((n, r) => n + (r.n ?? 0), 0), 0);
  let at = 4 + long;
  const column = () => {
    const out = new Int32Array(many);
    for (let i = 0; i < many; i++) {
      let byte = bytes[at++]!, n = byte & 127;
      for (let shift = 7; byte > 127; shift += 7) {
        byte = bytes[at++]!;
        n |= (byte & 127) << shift;
      }
      out[i] = n & 1 ? -((n >>> 1) + 1) : n >>> 1;
    }
    return out;
  };
  saved.steps = { t: column(), x: column(), y: column() };
  if (at !== bytes.length) throw new Error("the roads' file is not whole");
  return saved;
}

// The same with each run's steps as text again, for a test or a look at them.
export function asText<T extends Sent>({ steps, ...saved }: T) {
  let at = 0;
  return {
    ...saved,
    characters: saved.characters.map((c) => ({
      ...c,
      p: c.p.map(({ n = 0, d = "", ...run }) => {
        const own = steps ? Array.from({ length: n }, (_, i) => `${steps.t[at + i]!},${steps.x[at + i]!},${steps.y[at + i]!}`).join(";") : d;
        at += n;
        return { ...run, d: own };
      }),
    })),
  };
}
