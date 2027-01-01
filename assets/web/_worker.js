const installer = "__DMG_URL__";

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/download") return env.ASSETS.fetch(request);
    if (!["GET", "HEAD"].includes(request.method)) {
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
    }

    const headers = new Headers({ "User-Agent": "Modulr-Downloads" });
    const range = request.headers.get("Range");
    if (range) headers.set("Range", range);
    const upstream = await fetch(installer, {
      method: request.method,
      headers,
      redirect: "follow",
    });
    if (!upstream.ok || upstream.headers.get("Content-Type")?.includes("text/html")) {
      if (upstream.status === 416) return new Response(null, { status: 416 });
      return new Response("Download temporarily unavailable. Please try again.", {
        status: 502,
      });
    }

    const download = new Headers({
      "Content-Type": "application/octet-stream",
      "Content-Disposition": 'attachment; filename="' + installer.split("/").pop() + '"',
    });
    for (const name of [
      "Content-Length",
      "Content-Range",
      "Accept-Ranges",
      "ETag",
      "Last-Modified",
    ]) {
      const value = upstream.headers.get(name);
      if (value) download.set(name, value);
    }
    return new Response(upstream.body, {
      status: upstream.status,
      headers: download,
    });
  },
};
