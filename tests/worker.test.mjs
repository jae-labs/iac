import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const source = await readFile(new URL("../cloudflare/worker.js", import.meta.url), "utf8");
const { default: worker } = await import(
  `data:text/javascript;base64,${Buffer.from(source).toString("base64")}`
);

test("media proxy preserves range requests, query, and partial response", async (t) => {
  const upstream = t.mock.method(globalThis, "fetch", async () =>
    new Response("partial", {
      status: 206,
      headers: { "Content-Range": "bytes 0-6/100", "Content-Type": "video/mp4" },
    })
  );
  const response = await worker.fetch(new Request("https://media.example.test/v/a%20b.mp4?token=sample", {
    headers: { Range: "bytes=0-6" },
  }));
  assert.equal(upstream.mock.callCount(), 1);
  const [forwarded, options] = upstream.mock.calls[0].arguments;
  assert.equal(new URL(forwarded.url).pathname.endsWith("/o/v/a%20b.mp4"), true);
  assert.equal(new URL(forwarded.url).search, "?token=sample");
  assert.equal(forwarded.headers.get("Range"), "bytes=0-6");
  assert.equal(options.cf.cacheEverything, true);
  assert.equal(options.cf.cacheTtlByStatus["200-299"], 3600);
  assert.equal(response.status, 206);
  assert.equal(response.headers.get("Content-Range"), "bytes 0-6/100");
  assert.equal(response.headers.get("Content-Type"), "video/mp4");
  assert.equal(response.headers.get("Cache-Control"), "no-cache, must-revalidate");
  assert.equal(await response.text(), "partial");
});

test("successful full download preserves binary bytes without reading ahead", async (t) => {
  const bytes = Uint8Array.of(0x00, 0x80, 0xff, 0x0a);
  const upstream = new Response(bytes, {
    headers: {
      "Content-Type": "application/octet-stream",
      "Content-Length": String(bytes.length),
      ETag: '"media-v1"',
    },
  });
  t.mock.method(globalThis, "fetch", async () => upstream);

  const response = await worker.fetch(new Request("https://media.example.test/file.bin"));

  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Cache-Control"), "no-cache, must-revalidate");
  assert.equal(response.headers.get("Content-Type"), "application/octet-stream");
  assert.equal(response.headers.get("Content-Length"), String(bytes.length));
  assert.equal(response.headers.get("ETag"), '"media-v1"');
  assert.equal(upstream.bodyUsed, false, "return before buffering the upstream body");
  assert.deepEqual(new Uint8Array(await response.arrayBuffer()), bytes);
});

test("HEAD preserves media metadata without downloading a body", async (t) => {
  const upstream = t.mock.method(globalThis, "fetch", async (request) => {
    assert.equal(request.method, "HEAD");
    assert.equal(request.body, null);
    return new Response(null, {
      headers: {
        "Content-Type": "video/mp4",
        "Content-Length": "4096",
        ETag: '"media-v1"',
      },
    });
  });

  const response = await worker.fetch(new Request("https://media.example.test/video.mp4", {
    method: "HEAD",
  }));

  assert.equal(upstream.mock.callCount(), 1);
  assert.equal(response.status, 200);
  assert.equal(response.body, null);
  assert.equal(response.headers.get("Cache-Control"), "no-cache, must-revalidate");
  assert.equal(response.headers.get("Content-Type"), "video/mp4");
  assert.equal(response.headers.get("Content-Length"), "4096");
  assert.equal(response.headers.get("ETag"), '"media-v1"');
});

test("media revalidation preserves validators and a bodyless 304", async (t) => {
  const etag = '"media-v1"';
  const lastModified = "Tue, 08 Dec 2026 20:00:00 GMT";
  const upstream = t.mock.method(globalThis, "fetch", async () =>
    new Response(null, {
      status: 304,
      headers: { ETag: etag, "Last-Modified": lastModified },
    })
  );

  const response = await worker.fetch(new Request("https://media.example.test/video.mp4", {
    headers: { "If-None-Match": etag, "If-Modified-Since": lastModified },
  }));

  assert.equal(upstream.mock.callCount(), 1);
  const [forwarded] = upstream.mock.calls[0].arguments;
  assert.equal(forwarded.headers.get("If-None-Match"), etag);
  assert.equal(forwarded.headers.get("If-Modified-Since"), lastModified);
  assert.equal(response.status, 304);
  assert.equal(response.body, null);
  assert.equal(response.headers.get("ETag"), etag);
  assert.equal(response.headers.get("Last-Modified"), lastModified);
});

test("media resume forwards If-Range and preserves the replacement download", async (t) => {
  const fullBody = Uint8Array.of(0x10, 0x20, 0x30, 0x40);
  const upstream = t.mock.method(globalThis, "fetch", async () =>
    new Response(fullBody, {
      status: 200,
      headers: {
        ETag: '"media-v2"',
        "Accept-Ranges": "bytes",
        "Content-Length": String(fullBody.length),
      },
    })
  );

  const response = await worker.fetch(new Request("https://media.example.test/video.mp4", {
    headers: { Range: "bytes=2-", "If-Range": '"media-v1"' },
  }));

  assert.equal(upstream.mock.callCount(), 1);
  const [forwarded] = upstream.mock.calls[0].arguments;
  assert.equal(forwarded.headers.get("Range"), "bytes=2-");
  assert.equal(forwarded.headers.get("If-Range"), '"media-v1"');
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("ETag"), '"media-v2"');
  assert.equal(response.headers.get("Accept-Ranges"), "bytes");
  assert.equal(response.headers.get("Content-Length"), String(fullBody.length));
  assert.equal(response.headers.get("Content-Range"), null);
  assert.deepEqual(new Uint8Array(await response.arrayBuffer()), fullBody);
});

test("unsatisfied media range preserves the actual size for a retry", async (t) => {
  const upstream = t.mock.method(globalThis, "fetch", async () =>
    new Response(null, {
      status: 416,
      headers: { "Content-Range": "bytes */4", "Cache-Control": "public, max-age=3600" },
    })
  );

  const response = await worker.fetch(new Request("https://media.example.test/video.mp4", {
    headers: { Range: "bytes=20-" },
  }));

  assert.equal(upstream.mock.callCount(), 1);
  assert.equal(response.status, 416);
  assert.equal(response.headers.get("Content-Range"), "bytes */4");
  assert.match(response.headers.get("Cache-Control"), /(?:^|,\s*)no-store(?:,|$)/);
});

for (const status of [403, 404, 500, 503]) {
  test(`response ${status} is not cached by the browser or edge`, async (t) => {
    const upstream = t.mock.method(globalThis, "fetch", async () =>
      new Response("unavailable", { status, headers: { "Cache-Control": "public, max-age=3600" } })
    );
    const response = await worker.fetch(new Request("https://media.example.test/missing"));
    assert.equal(response.status, status);
    assert.equal(response.headers.get("Cache-Control"), "no-store, no-cache, must-revalidate, max-age=0");
    assert.equal(await response.text(), "unavailable");
    const [, options] = upstream.mock.calls[0].arguments;
    assert.equal(options.cf.cacheTtlByStatus[status < 500 ? "400-499" : "500-599"], 0);
  });
}
