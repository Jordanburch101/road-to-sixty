// Levels reached, on the timeline (crowd.ts): the game's own level-up, the
// golden light that rises round a character, made from the pictures its model
// uses. Every level has one; each tenth is larger, with its level between two
// gold lines as the game announces it, and 60 the largest. Launch night has
// hundreds at once, so the light is drawn once, into a sheet of its frames,
// and each level-up is then one picture a frame.

const LIGHT = 1867;                     // milliseconds the light lasts, as long as the model's
const FRAMES = 40, ACROSS = 8;          // of the sheet
const WIDE = 176, HIGH = 240;           // a frame's pixels
const FOOT = 196;                       // how far down it the ground is
const GOLD = "#ffd100";                 // the game's own, of its headings
const FONT = '400 1px "Friz Quadrata", "Cinzel"';        // the game's own (font.ts), or as near as an open font comes, with full-height numerals
const AGAIN = 700;                      // a character's next level within this many milliseconds only changes its number
const APART = 20;                       // pixels: nearer than this to a light just begun, an ordinary level shows none
const MOST = 70;                        // lights at once
const FAR_BANNERS = 4;                  // tenth levels announced at once with the whole world in view; the rest have their number

type Ding = { who: object; level: number; from: number; tier: number; light: boolean };

const clamp = (p: number) => Math.min(1, Math.max(0, p));
const easeOut = (p: number) => 1 - (1 - clamp(p)) ** 3;
const spring = (p: number) => 1 + 2.7 * (clamp(p) - 1) ** 3 + 1.7 * (clamp(p) - 1) ** 2;
const tierOf = (level: number) => (level >= 60 ? 2 : level % 10 === 0 ? 1 : 0);
const lengthOf = (tier: number) => [LIGHT, 2700, 4200][tier];

// The light's frames, from the model's glow, star and ring of flames.
function drawSheet(glow: HTMLImageElement, star: HTMLImageElement, flames: HTMLImageElement): HTMLCanvasElement {
  const sheet = document.createElement("canvas"), rows = Math.ceil(FRAMES / ACROSS);
  sheet.width = WIDE * ACROSS;
  sheet.height = HIGH * rows;
  const pen = sheet.getContext("2d")!, middle = WIDE / 2;
  // Any spread of numbers does, as long as it is the same each time.
  const spread = (n: number) => (Math.sin(n * 127.1) * 43758.5453) % 1 * 0.5 + 0.5;

  // The ring of flames stands round the character: strips of it, a half at a time.
  function ring(radius: number, up: number, tall: number, turn: number, alpha: number, front: boolean) {
    const strips = 28, piece = flames.width / strips / 2;
    pen.globalAlpha = alpha * (front ? 1 : 0.5);
    for (let i = 0; i < strips; i++) {
      const a = (i / strips) * Math.PI, b = ((i + 1) / strips) * Math.PI;
      const x = middle - Math.cos(a) * radius, w = middle - Math.cos(b) * radius - x, y = FOOT - up + Math.sin((a + b) / 2) * radius * 0.34 * (front ? 1 : -1);
      const from = ((i + (front ? 0 : strips)) * piece + turn * flames.width) % (flames.width - piece);
      pen.drawImage(flames, from, 0, piece, flames.height, x, y - tall, w + 0.4, tall);
    }
  }

  for (let f = 0; f < FRAMES; f++) {
    const p = f / (FRAMES - 1), gone = 1 - easeOut((p - 0.55) / 0.45) ** 1.5;
    pen.save();
    pen.translate((f % ACROSS) * WIDE, Math.floor(f / ACROSS) * HIGH);
    pen.beginPath();
    pen.rect(0, 0, WIDE, HIGH);
    pen.clip();
    pen.globalCompositeOperation = "lighter";
    const rings = [0, 0.16, 0.32].map((late) => ({ q: (p - late) / 0.62 })).filter(({ q }) => q > 0 && q < 1)
      .map(({ q }) => ({ radius: 30 + 14 * easeOut(q), up: 100 * q ** 1.3, tall: 62 * (1 - 0.35 * q), turn: q * 0.4, alpha: Math.min(1, q / 0.12) * (1 - q) ** 0.8 }));
    for (const r of rings) ring(r.radius, r.up, r.tall, r.turn, r.alpha, false);
    // The light on the ground, and the column of it going up.
    pen.globalAlpha = Math.min(1, p / 0.08) * gone;
    pen.drawImage(glow, middle - 80, FOOT - 30, 160, 60);
    const column = easeOut(p / 0.28);
    pen.globalAlpha = 0.5 * Math.min(1, p / 0.08) * gone;
    pen.drawImage(glow, middle - 46, FOOT - 190 * column, 92, 215 * column);
    pen.globalAlpha *= 0.7;
    pen.drawImage(glow, middle - 20, FOOT - 205 * column, 40, 230 * column);
    for (const r of rings) ring(r.radius, r.up, r.tall, r.turn, r.alpha, true);
    // Sparks rising in it.
    for (let n = 0; n < 22; n++) {
      const q = (p - spread(n) * 0.5) / (0.35 + 0.15 * spread(n + 50));
      if (q <= 0 || q >= 1) continue;
      const a = spread(n + 100) * Math.PI * 2 + q * 1.5, size = (9 + 17 * spread(n + 150)) * Math.sin(Math.PI * q);
      const x = middle + Math.cos(a) * (16 + 28 * spread(n + 200)), y = FOOT - 8 + Math.sin(a) * 9 - (50 + 110 * spread(n + 250)) * q;
      pen.globalAlpha = 1;
      pen.drawImage(star, x - size / 2, y - size / 2, size, size);
    }
    // The burst it begins with.
    if (p < 0.3) {
      const size = 60 + 110 * easeOut(p / 0.2);
      pen.globalAlpha = 1 - p / 0.3;
      pen.drawImage(star, middle - size / 2, FOOT - 24 - size / 2, size, size);
    }
    pen.restore();
  }
  return sheet;
}

export function createDings(base: string) {
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  let sheet: HTMLCanvasElement | null = null;
  const ready = Promise.all(["glow", "star", "flames"].map(async (name) => {
    const image = new Image();
    image.src = `${base}/game/ding-${name}.webp`;
    await image.decode();
    return image;
  })).then(([glow, star, flames]) => (sheet = drawSheet(glow, star, flames))).catch((error) => console.warn("No level-up light:", error));
  document.fonts.load(FONT).catch(() => {});    // (the canvas doesn't ask for it by itself)
  const dings = new Map<object, Ding>();        // one a character, the newest last

  return {
    ready,
    clear: () => dings.clear(),
    reached(who: object, level: number) {
      const now = performance.now(), was = dings.get(who), tier = tierOf(level);
      // Levels come faster than the light: the one showing takes the new number.
      if (was && tier <= was.tier && (was.tier > 0 || now - was.from < AGAIN)) {
        if (was.tier === 0) was.level = level;
        return;
      }
      dings.delete(who);
      dings.set(who, { who, level, from: now, tier, light: true });
    },
    // placeOf: where a character is on screen, or null when it isn't. r: its icon's radius; wide: the map's width. True while any shows.
    draw(ctx: CanvasRenderingContext2D, placeOf: (who: object) => [number, number] | null, r: number, wide: number): boolean {
      const now = performance.now(), shown: { d: Ding; x: number; y: number; age: number }[] = [];
      for (const d of dings.values()) {
        if (now - d.from > lengthOf(d.tier)) {
          dings.delete(d.who);
          continue;
        }
        const at = placeOf(d.who);
        if (at) shown.push({ d, x: at[0], y: at[1], age: now - d.from });
      }
      // A crowd levelling on one spot would be one blaze: the greater levels
      // go first, and an ordinary one near a light already there has only its number.
      shown.sort((a, b) => b.d.tier - a.d.tier || (a.d.tier > 0 ? b.d.level - a.d.level : 0) || a.d.from - b.d.from);
      const lit: typeof shown = [];
      for (const s of shown) {
        if (s.age > LIGHT || !s.d.light) continue;
        if (s.age < 40 && s.d.tier === 0 && (lit.length >= MOST || lit.some((l) => Math.hypot(l.x - s.x, l.y - s.y) < APART))) s.d.light = false;
        else lit.push(s);
      }
      // Where each level is written. None goes over another: the greater, then
      // the earlier, has the place. Far out only so many are announced.
      type Word = { d: Ding; x: number; y: number; age: number; size: number; half: number; tall: number; alpha: number; big: boolean };
      const words: Word[] = [], most = r < 9 ? FAR_BANNERS : Infinity;
      let banners = 0;
      for (const { d, x, y, age } of shown) {
        const big = d.tier === 2 || (d.tier === 1 && banners < most), tier = big ? d.tier : 0;
        // (on a phone no wider than a third of the screen)
        const size = Math.min([Math.max(11, r), Math.max(14, r * 1.75), Math.max(24, r * 2.6)][tier], Math.max(11, wide / 26));
        const word = { d, x, y: y - r - size * 0.9 - (still.matches ? 0 : 9 * easeOut(age / 900)), age, size, half: size * (big ? 2.7 : 0.7), tall: size * (big ? 0.95 : 0.5),
          alpha: clamp(age / 120) * clamp((lengthOf(d.tier) - age) / 450), big };
        if (words.some((w) => Math.abs(w.x - x) < w.half + word.half && Math.abs(w.y - word.y) < w.tall + word.tall)) continue;
        words.push(word);
        if (big) banners++;
      }
      // An announcement's dark band goes under the light, or it would hide it.
      for (const w of words) if (w.big) band(ctx, w.x, w.y, w.size, easeOut((w.age - 60) / 500), w.alpha, false);
      if (sheet && !still.matches) {
        ctx.globalCompositeOperation = "lighter";
        ctx.globalAlpha = 1;
        for (const { d, x, y, age } of lit.reverse()) {      // (the greatest over the rest)
          const f = Math.min(FRAMES - 1, Math.floor((age / LIGHT) * FRAMES)), size = (r / 22) * [1, 1.6, 2.4][d.tier];
          ctx.drawImage(sheet, (f % ACROSS) * WIDE, Math.floor(f / ACROSS) * HIGH, WIDE, HIGH, x - (WIDE / 2) * size, y + r * 0.7 - FOOT * size, WIDE * size, HIGH * size);
        }
        ctx.globalCompositeOperation = "source-over";
      }
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.lineJoin = "round";
      for (const { d, x, y, age, size, alpha, big } of words) {
        const text = big ? `Level ${d.level}` : String(d.level), grown = still.matches ? 1 : spring((age - 80) / 260);
        if (big) band(ctx, x, y, size, easeOut((age - 60) / 500), alpha, true);
        if (grown <= 0.05) continue;
        ctx.save();
        ctx.translate(x, y);
        ctx.scale(grown, grown);
        ctx.globalAlpha = alpha;
        ctx.font = FONT.replace("1px", `${size}px`);
        ctx.lineWidth = Math.max(3, size / 6);
        ctx.strokeStyle = "rgba(20,10,0,0.9)";
        ctx.strokeText(text, 0, 0);
        ctx.fillStyle = GOLD;
        ctx.fillText(text, 0, 0);
        ctx.restore();
      }
      ctx.globalAlpha = 1;
      return dings.size > 0;
    },
  };
}

// The game's announcement: a dark band, and the two gold lines along it, opening from the middle.
function band(ctx: CanvasRenderingContext2D, x: number, y: number, size: number, open: number, alpha: number, lines: boolean) {
  const half = size * 5 * open, tall = size * 0.85;
  if (half < 1) return;
  const [colour, most] = lines ? ["255,209,80", 1] : ["12,7,2", 0.6], fade = ctx.createLinearGradient(x - half, 0, x + half, 0);
  fade.addColorStop(0, `rgba(${colour},0)`);
  fade.addColorStop(0.5, `rgba(${colour},${most})`);
  fade.addColorStop(1, `rgba(${colour},0)`);
  ctx.globalAlpha = alpha;
  ctx.fillStyle = fade;
  if (lines) {
    const line = Math.max(1.5, size / 14);
    ctx.fillRect(x - half, y - tall - line, half * 2, line);
    ctx.fillRect(x - half, y + tall, half * 2, line);
  } else ctx.fillRect(x - half, y - tall, half * 2, tall * 2);
}
