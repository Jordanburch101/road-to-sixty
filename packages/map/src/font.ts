// The game's own lettering, Friz Quadrata, for every name on the maps. Its
// file is the game's, so it is with the map's other art and not in the
// repo (scripts/relief/webworld.py puts it there); without it the names
// are in the open fonts that come nearest.

export const FRIZ = "Friz Quadrata";
let coming: Promise<unknown> | null = null;
// base: the address of the map's art.
export function loadFriz(base: string): Promise<unknown> {
  if (coming) return coming;
  const face = new FontFace(FRIZ, `url("${base}/fonts/frizqt.ttf")`);
  document.fonts.add(face);
  return (coming = face.load().catch((e) => {
    document.fonts.delete(face);
    console.warn("The game's font did not load:", e);
  }));
}
