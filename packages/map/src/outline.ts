// Whether a spot lies in an outline: a city that opens a quarter at a time has one for each (relief/quarters.py).
export type Outline = [number, number][];

export function inOutline(x: number, y: number, line: Outline): boolean {
  let is = false;
  line.forEach(([ax, ay], i) => {
    const [bx, by] = line.at(i - 1)!;
    if (ay > y !== by > y && x < ((bx - ax) * (y - ay)) / (by - ay) + ax) is = !is;
  });
  return is;
}
