import { expect, test } from "bun:test";
import { shineAt } from "./wells";

test("a well's light never goes out, nor is ever more than whole", () => {
  for (let s = 0; s < 60; s += 0.25) {
    const [light, a, b] = shineAt(s, 23);
    expect(light).toBeGreaterThan(0.6);
    expect(light).toBeLessThanOrEqual(1);
    expect(a + b).toBeCloseTo(0.5);           // one set of ripples comes as the other goes
  }
});
