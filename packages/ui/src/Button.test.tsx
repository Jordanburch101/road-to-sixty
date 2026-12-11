import { expect, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import { Button } from "./Button";

test("the default button keeps its own height, padding and text", () => {
  const html = renderToStaticMarkup(<Button>Save</Button>);
  expect(html).toContain("h-9");
  expect(html).toContain("px-3.5");
  expect(html).toContain("text-[13px]");
});

test("a small button sets the small height, padding and text itself", () => {
  const html = renderToStaticMarkup(<Button size="small">Save</Button>);
  expect(html).toContain("h-[30px]");
  expect(html).toContain("px-3 ");
  expect(html).toContain("text-xs");
  expect(html).not.toContain("px-3.5");
  expect(html).not.toContain("text-[13px]");
});

test("the caller's classes still join the size classes", () => {
  const html = renderToStaticMarkup(<Button size="small" className="ml-auto">Save</Button>);
  expect(html).toContain("ml-auto");
  expect(html).toContain("h-[30px]");
});
