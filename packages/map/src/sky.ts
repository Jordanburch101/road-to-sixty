// Where the moon stands by the hour, and what hour it is on the servers,
// whose clock the game's day and night keep to. The light of each hour is
// night.ts's.

// Where the moon stands, 0 to 1 across its way: from 18:00 to 6:00, then it
// waits unseen, and goes back at noon.
export function moonAt(hour: number): number {
  const since = (hour + 6) % 24;
  return since <= 12 ? since / 12 : since < 18 ? 1 : 0;
}

// Every Forever realm, wherever its players are, has its day and night by US
// time (Jordan, in game). Pacific, as Blizzard's own: which US zone is not
// checked yet.
export const SERVER_ZONE = "America/Los_Angeles";

// The hour of the day somewhere, 21.5 for half past nine in the evening.
// Asking for a zone's time is slow, so how far ahead it is is kept for each hour.
const clocks = new Map<string, Intl.DateTimeFormat>(), ahead = new Map<string, number>();
export function hourIn(zone: string, unix: number): number {
  const key = `${zone} ${Math.floor(unix / 3600)}`;
  let by = ahead.get(key);
  if (by === undefined) {
    let clock = clocks.get(zone);
    if (!clock) clocks.set(zone, (clock = new Intl.DateTimeFormat("en-GB", { timeZone: zone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" })));
    const at = Math.floor(unix / 3600) * 3600, [h, m] = clock.format(new Date(at * 1000)).split(":").map(Number);
    by = h + m / 60 - (at / 3600) % 24;
    ahead.set(key, by);
  }
  return (((unix / 3600 + by) % 24) + 24) % 24;
}
