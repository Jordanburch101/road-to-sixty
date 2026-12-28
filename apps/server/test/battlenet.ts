// Signing in through the stand-in for Battle.net (battlenet-server.ts).
import { app } from "../src/app";
import { player } from "./battlenet-server";

const cookies = (r: Response) => r.headers.getSetCookie().map((c) => c.split(";")[0]).join("; ");

// Signs in through the whole Battle.net round trip and returns the sign-in
// cookie, as a browser would hold it.
export async function signIn(as: Partial<typeof player> = {}): Promise<string> {
  Object.assign(player, { id: 1234, battletag: "Ann#1234" }, as);
  const start = await app.handle(
    new Request("http://localhost:3000/api/auth/sign-in/social", {
      method: "POST",
      headers: { "content-type": "application/json", origin: "http://localhost:3000" },
      body: JSON.stringify({ provider: "battlenet", callbackURL: "/link" }),
    }),
  );
  const { url } = (await start.json()) as { url: string };
  const authorize = await fetch(url, { redirect: "manual" });
  const callback = await app.handle(
    new Request(authorize.headers.get("location")!, {
      headers: { cookie: cookies(start), "user-agent": "Test Browser", "x-forwarded-for": "203.0.113.9" },
    }),
  );
  if (callback.status !== 302) throw new Error(`sign-in failed: ${callback.status} ${await callback.text()}`);
  return cookies(callback);
}
