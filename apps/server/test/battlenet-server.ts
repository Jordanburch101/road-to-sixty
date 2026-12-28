// A stand-in for Battle.net's sign-in, so the tests sign in without a
// browser: it signs in whoever `player` says. bunfig.toml loads it before
// any test, as src/config.ts reads BATTLENET_URL once, when it is first
// imported; so nothing here may import from src. The system picks a free
// port: a fixed one was sometimes taken by an outgoing connection.
export const player = { id: 1234, battletag: "Ann#1234" };

const server = Bun.serve({
  port: 0,
  fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === "/authorize") {
      const back = new URL(url.searchParams.get("redirect_uri")!);
      back.searchParams.set("code", `code-${player.id}`);
      back.searchParams.set("state", url.searchParams.get("state")!);
      return Response.redirect(back.toString(), 302);
    }
    if (url.pathname === "/token") return Response.json({ access_token: `token-${player.id}`, token_type: "bearer", expires_in: 3600 });
    if (url.pathname === "/userinfo") {
      // An id of 0 stands for a reply that names no account at all.
      return Response.json(player.id ? { sub: String(player.id), id: player.id, battletag: player.battletag } : { battletag: player.battletag });
    }
    return new Response("not found", { status: 404 });
  },
});
process.env.BATTLENET_URL = `http://localhost:${server.port}`;
