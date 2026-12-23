// Numbers that go after others softly: they set off slowly, and come to rest
// slowly, whenever and however far what they are after moves.
export function easing(count: number) {
  const half = new Array<number>(count).fill(0), now = new Array<number>(count).fill(0);
  return {
    now,
    // since: how long, in the time it takes them to go most of the way there.
    go(to: number[], since: number) {
      const part = 1 - Math.exp(-since);
      for (let i = 0; i < count; i++) {
        // (each after one that is itself on its way: that is what makes the start soft)
        half[i] += (to[i] - half[i]) * part;
        now[i] += (half[i] - now[i]) * part;
        if (Math.abs(to[i] - now[i]) < 0.002 && Math.abs(to[i] - half[i]) < 0.002) half[i] = now[i] = to[i];
      }
    },
  };
}
