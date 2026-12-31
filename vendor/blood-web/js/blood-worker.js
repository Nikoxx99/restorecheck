// blood-worker.js — zero-dependency Cloudflare / Fetch API adapter for Blood `web.worker`.
// Matches the line-framed `WorkerReq` / `WorkerAction` protocol in pkg/web/worker.blood.

const te = new TextEncoder();
const td = new TextDecoder("utf-8");
const MAX_STEPS = 16;

export function encodeWorkerReq(method, url, headers, body, env = {}) {
  let host = "";
  let path = "/";
  let query = "";
  try {
    const u = new URL(url);
    host = u.hostname;
    path = u.pathname || "/";
    query = (u.search || "").replace(/^\?/, "");
  } catch {
    // Relative/malformed URL: keep the empty defaults.
  }
  const lines = [
    String(method || "GET").toUpperCase(),
    String(url || ""),
    host,
    path,
    query,
    env.CANONICAL_HOST || "",
    env.ANY_HOST ? "1" : "0",
  ];
  let hdrs = "";
  const add = (name, value) => { hdrs += `${name}: ${value}\n`; };
  if (headers) {
    if (typeof headers.forEach === "function" && !Array.isArray(headers)) {
      headers.forEach((value, name) => add(name, value));
    } else if (Array.isArray(headers)) {
      for (const [name, value] of headers) add(name, value);
    } else {
      for (const [name, value] of Object.entries(headers)) add(name, value);
    }
  }
  return `${lines.join("\n")}\n${hdrs}\n${body || ""}`;
}

export function decodeWorkerAction(bytes) {
  const s = td.decode(bytes);
  let pos = 0;
  const nextLine = () => {
    const i = s.indexOf("\n", pos);
    if (i === -1) {
      const line = s.slice(pos);
      pos = s.length;
      return line;
    }
    const line = s.slice(pos, i);
    pos = i + 1;
    return line;
  };
  const head = nextLine();
  const headers = [];
  const respHeaders = [];
  while (pos <= s.length) {
    const line = nextLine();
    if (line === "") break;
    if (line.startsWith("H:") || line.startsWith("R:")) {
      const j = line.indexOf(":", 2);
      if (j !== -1) {
        const pair = [line.slice(2, j), line.slice(j + 1)];
        (line[0] === "H" ? headers : respHeaders).push(pair);
      }
    }
  }
  const body = s.slice(pos);
  const sp = head.indexOf(" ");
  const kind = sp === -1 ? head : head.slice(0, sp);
  const tail = sp === -1 ? "" : head.slice(sp + 1);
  if (kind === "REPLY") {
    return { kind, status: Number(tail) || 200, headers, body };
  }
  if (kind === "REPLY_B64") {
    return { kind: "REPLY", status: Number(tail) || 200, headers, body: Uint8Array.from(atob(body), (c) => c.charCodeAt(0)) };
  }
  if (kind === "STREAM") {
    const p = tail.split(" ");
    return { kind, reqId: Number(p[0]) >>> 0, status: Number(p[1]) || 200, delayMs: Number(p[2]) >>> 0, headers, body };
  }
  if (kind === "REDIRECT") {
    const i = tail.indexOf(" ");
    const status = i === -1 ? Number(tail) || 302 : Number(tail.slice(0, i)) || 302;
    const location = i === -1 ? "" : tail.slice(i + 1);
    return { kind, status, location };
  }
  if (kind === "PROXY") {
    const i = tail.indexOf(" ");
    return {
      kind,
      method: i === -1 ? "GET" : tail.slice(0, i),
      url: i === -1 ? "" : tail.slice(i + 1),
      headers,
      respHeaders,
    };
  }
  if (kind === "ASSET") {
    const p = tail.split(" ");
    return { kind, cacheImmutableIfV: p[0] === "1", noindex: p[1] === "1", headers };
  }
  if (kind === "FETCH") {
    const a = tail.indexOf(" ");
    const b = a === -1 ? -1 : tail.indexOf(" ", a + 1);
    const c = b === -1 ? -1 : tail.indexOf(" ", b + 1);
    if (a === -1 || b === -1 || c === -1) throw new Error(`blood-worker: bad FETCH head "${head}"`);
    return {
      kind,
      reqId: Number(tail.slice(0, a)) >>> 0,
      cacheTtl: Number(tail.slice(a + 1, b)) >>> 0,
      method: tail.slice(b + 1, c),
      url: tail.slice(c + 1),
      headers,
    };
  }
  throw new Error(`blood-worker: unknown action "${head}"`);
}

function pairsToHeaders(pairs, target = new Headers(), append = true) {
  for (const [name, value] of pairs) {
    if (append) target.append(name, value);
    else target.set(name, value);
  }
  return target;
}

async function runFetchAction(action, env, ctx, bodyText) {
  const h = pairsToHeaders(action.headers);
  const hasBody = action.method !== "GET" && action.method !== "HEAD";
  const cache = typeof caches !== "undefined" && caches && caches.default ? caches.default : null;
  const canCache = action.cacheTtl > 0 && cache && action.method === "GET" && typeof cache.match === "function";
  const key = canCache ? new Request(action.url, { method: "GET" }) : null;
  if (canCache) {
    try {
      const hit = await cache.match(key);
      if (hit) return { status: hit.status, body: await hit.text() };
    } catch {
      // Cache lookup failures fall through to the network.
    }
  }
  try {
    const res = await fetch(action.url, {
      method: action.method,
      headers: h,
      body: hasBody ? bodyText : undefined,
    });
    const text = await res.text();
    if (canCache && res.ok && typeof cache.put === "function") {
      const toCache = new Response(text, {
        status: res.status,
        headers: {
          "content-type": res.headers.get("content-type") || "text/plain; charset=utf-8",
          "cache-control": `public, max-age=${action.cacheTtl}`,
        },
      });
      const put = Promise.resolve(cache.put(key, toCache)).catch(() => {});
      if (ctx && typeof ctx.waitUntil === "function") ctx.waitUntil(put);
      else await put;
    }
    return { status: res.status, body: text };
  } catch (e) {
    return { status: 0, body: String((e && e.message) || e) };
  }
}

function alloc(ex, bytes) {
  const cap = Math.max(bytes.byteLength, 1);
  const ptr = ex.blood_alloc(cap, 16) >>> 0;
  if (bytes.byteLength > 0) new Uint8Array(ex.memory.buffer, ptr, bytes.byteLength).set(bytes);
  return { ptr, cap, len: bytes.byteLength };
}

function free(ex, b) {
  if (b && b.ptr) ex.blood_free(b.ptr, b.cap);
}

function callOut(ex, fn) {
  let cap = 8192;
  let ptr = ex.blood_alloc(cap, 16) >>> 0;
  try {
    let need = fn(ptr, cap) >>> 0;
    while (need > cap) {
      ex.blood_free(ptr, cap);
      cap = Math.max(need, cap * 2);
      ptr = ex.blood_alloc(cap, 16) >>> 0;
      need = fn(ptr, cap) >>> 0;
    }
    return new Uint8Array(ex.memory.buffer, ptr, need).slice();
  } finally {
    ex.blood_free(ptr, cap);
  }
}

function callResume(ex, handle, reqId, status, bodyBytes) {
  const body = alloc(ex, bodyBytes);
  let cap = 8192;
  let ptr = ex.blood_alloc(cap, 16) >>> 0;
  try {
    let need = ex.bw_http_resume(handle, reqId, status, body.ptr, body.len, ptr, cap) >>> 0;
    while (need > cap) {
      ex.blood_free(ptr, cap);
      cap = Math.max(need, cap * 2);
      ptr = ex.blood_alloc(cap, 16) >>> 0;
      need = ex.bw_http_flush
        ? ex.bw_http_flush(handle, ptr, cap) >>> 0
        : ex.bw_http_resume(handle, reqId, status, body.ptr, body.len, ptr, cap) >>> 0;
    }
    return new Uint8Array(ex.memory.buffer, ptr, need).slice();
  } finally {
    ex.blood_free(ptr, cap);
    free(ex, body);
  }
}

function closeHandle(ex, handle) {
  if (typeof ex.bw_http_close === "function") ex.bw_http_close(handle);
}

// Runs FETCH steps until the handler returns an action the caller has to act on.
async function settle(ex, handle, bytes, env, ctx, bodyText) {
  for (let step = 0; step < MAX_STEPS; step++) {
    const action = decodeWorkerAction(bytes);
    if (action.kind !== "FETCH") return action;
    const res = await runFetchAction(action, env, ctx, bodyText);
    bytes = callResume(ex, handle, action.reqId, res.status, te.encode(res.body));
  }
  throw new Error("blood-worker: too many fetch steps");
}

// Pulls one chunk per STREAM step. The handle stays open until the handler ends the stream with a
// REPLY, a step fails, or the client disconnects.
function streamBody(ex, handle, first, env, ctx, bodyText) {
  const none = new Uint8Array(0);
  let action = first;
  let open = true;
  let wake = null;
  const close = () => {
    if (!open) return;
    open = false;
    closeHandle(ex, handle);
  };
  const toBytes = (body) => (typeof body === "string" ? te.encode(body) : body);
  return new ReadableStream({
    start(ctl) {
      const chunk = toBytes(first.body);
      if (chunk.byteLength > 0) ctl.enqueue(chunk);
    },
    async pull(ctl) {
      try {
        // An empty chunk enqueues nothing, and the stream only pulls again after an enqueue.
        for (;;) {
          await new Promise((resolve) => { wake = resolve; setTimeout(resolve, action.delayMs); });
          if (!open) return;
          action = await settle(ex, handle, callResume(ex, handle, action.reqId, 200, none), env, ctx, bodyText);
          if (!open) return;
          if (action.kind !== "STREAM" && action.kind !== "REPLY") {
            throw new Error(`blood-worker: ${action.kind} cannot follow STREAM`);
          }
          const chunk = toBytes(action.body);
          if (chunk.byteLength > 0) ctl.enqueue(chunk);
          if (action.kind === "REPLY") {
            close();
            ctl.close();
            return;
          }
          if (chunk.byteLength > 0) return;
        }
      } catch (e) {
        if (!open) return;
        close();
        throw e;
      }
    },
    cancel() {
      close();
      wake?.();
    },
  }, { highWaterMark: 0 });
}

async function invoke(ex, inBuf, env, ctx, bodyText) {
  if (typeof ex.bw_http_start === "function" && typeof ex.bw_http_resume === "function") {
    const handle = ex.bw_http_start(inBuf.ptr, inBuf.len);
    let streaming = false;
    try {
      const action = await settle(ex, handle, callResume(ex, handle, 0, 0, new Uint8Array(0)), env, ctx, bodyText);
      if (action.kind === "STREAM") {
        action.stream = streamBody(ex, handle, action, env, ctx, bodyText);
        streaming = true;
      }
      return action;
    } finally {
      if (!streaming) closeHandle(ex, handle);
    }
  }
  if (typeof ex.bw_http_handle === "function") {
    return decodeWorkerAction(callOut(ex, (ptr, cap) => ex.bw_http_handle(inBuf.ptr, inBuf.len, ptr, cap)));
  }
  throw new Error("blood-worker: missing bw_http_handle or bw_http_start/bw_http_resume");
}

async function materialize(action, request, env, bodyText) {
  if (action.kind === "REPLY") {
    const h = pairsToHeaders(action.headers);
    const noBody = action.status === 204 || action.status === 205 || action.status === 304 || action.status < 200;
    return new Response(noBody ? null : action.body, { status: action.status, headers: h });
  }
  if (action.kind === "STREAM") {
    if (!action.stream) throw new Error("blood-worker: STREAM needs bw_http_start and bw_http_resume");
    return new Response(action.stream, { status: action.status, headers: pairsToHeaders(action.headers) });
  }
  if (action.kind === "REDIRECT") {
    return new Response(null, { status: action.status, headers: { location: action.location } });
  }
  if (action.kind === "PROXY") {
    const h = pairsToHeaders(action.headers);
    const hasBody = action.method !== "GET" && action.method !== "HEAD";
    const up = await fetch(action.url, { method: action.method, headers: h, body: hasBody ? bodyText : undefined });
    if (!up.ok) return new Response("bad gateway", { status: 502 });
    return new Response(up.body, { status: up.status, headers: pairsToHeaders(action.respHeaders) });
  }
  if (action.kind === "ASSET") {
    if (!env.ASSETS || typeof env.ASSETS.fetch !== "function") return new Response("not found", { status: 404 });
    const res = await env.ASSETS.fetch(request);
    const h = pairsToHeaders(action.headers, new Headers(res.headers), false);
    const u = new URL(request.url);
    const ct = (h.get("content-type") || "").toLowerCase();
    if (!h.has("cache-control")) {
      const immutable = action.cacheImmutableIfV
        && (u.pathname.startsWith("/assets/") || u.pathname.startsWith("/fonts/") || u.searchParams.has("v"));
      if (immutable) h.set("cache-control", "public, max-age=31536000, immutable");
      else if (ct.startsWith("text/html") || u.pathname.endsWith("/") || u.pathname.endsWith(".html")) {
        h.set("cache-control", "max-age=0, must-revalidate");
      }
    }
    if (action.noindex) h.set("x-robots-tag", "noindex, nofollow");
    return new Response(res.body, { status: res.status, headers: h });
  }
  throw new Error(`blood-worker: unresolved action ${action.kind}`);
}

async function loadModule(src) {
  if (src instanceof WebAssembly.Module) return src;
  if (typeof src === "string") {
    const res = await fetch(src);
    if (WebAssembly.compileStreaming) {
      try { return await WebAssembly.compileStreaming(res.clone()); } catch {
        // Fall back to buffering when the response lacks an wasm MIME type.
      }
    }
    return WebAssembly.compile(await res.arrayBuffer());
  }
  return WebAssembly.compile(src);
}

export function createWorker(wasmModuleOrBytes) {
  let ex = null;
  let booting = null;
  const ready = () => {
    if (ex) return Promise.resolve(ex);
    if (!booting) {
      booting = (async () => {
        const mod = await loadModule(wasmModuleOrBytes);
        const imports = WebAssembly.Module.imports(mod);
        if (imports.length !== 0) throw new Error(`blood-worker: expected 0 imports, got ${imports.length}`);
        const inst = await WebAssembly.instantiate(mod, {});
        const e = inst.exports;
        if (e.__wasm_call_ctors) e.__wasm_call_ctors();
        ex = e;
        return e;
      })();
    }
    return booting;
  };
  return {
    async fetch(request, env = {}, ctx) {
      const e = await ready();
      let bodyText = "";
      if (request.method !== "GET" && request.method !== "HEAD") {
        bodyText = await request.clone().text();
      }
      const reqBytes = te.encode(encodeWorkerReq(request.method, request.url, request.headers, bodyText, env));
      const inBuf = alloc(e, reqBytes);
      try {
        const action = await invoke(e, inBuf, env, ctx, bodyText);
        return await materialize(action, request, env, bodyText);
      } finally {
        free(e, inBuf);
      }
    },
  };
}
