function assetURL(path, version) {
  const url = new URL(path, import.meta.url);
  if (version != null && /^https?:$/.test(url.protocol)) url.searchParams.set("t", version);
  return url.href;
}

export async function fetchManifest(version) {
  try {
    const url = assetURL("./Resources/web-manifest.json", version);
    const res = await fetch(url, version != null ? { cache: "no-store" } : undefined);
    if (!res.ok) return null;
    const manifest = await res.json();
    if (manifest?.images && typeof manifest.images === "object") {
      const images = {};
      for (const [key, value] of Object.entries(manifest.images)) {
        images[key] = typeof value === "string" ? assetURL(value, version) : value;
      }
      return { ...manifest, images };
    }
    return manifest;
  } catch {
    return null;
  }
}

// Packages using .wasm.zst ship the fzstd ES module next to the WASI shim.
// Feed blocks straight to compileStreaming instead of buffering the entire app.
async function decodeZstd(body) {
  const { Decompress } = await import("./app/fzstd.mjs");
  let decoder;
  return body.pipeThrough(new TransformStream({
    start(controller) { decoder = new Decompress(block => controller.enqueue(block)); },
    transform(chunk) { decoder.push(chunk); },
    flush() { decoder.push(new Uint8Array(), true); },
  }));
}

// Compile before replacing a live app so a bad rebuild leaves it running.
async function compileModule(source, version, signal) {
  if (source instanceof WebAssembly.Module) return source;
  const url = new URL(source, import.meta.url);
  if (version != null) url.searchParams.set("t", version);
  let response = await fetch(url, { signal, cache: version == null ? "default" : "no-store" });
  if (!response.ok) throw new Error(`Failed to fetch ${url.pathname}: HTTP ${response.status}`);
  // Static hosts may serve compressed files as opaque bytes or via Content-Encoding.
  const encoding = response.headers.get("Content-Encoding");
  let body = response.body;
  if (url.pathname.endsWith(".gz") && !encoding?.includes("gzip")) {
    body = body.pipeThrough(new DecompressionStream("gzip"));
  } else if (url.pathname.endsWith(".zst") && !encoding?.includes("zstd")) {
    body = await decodeZstd(body);
  }
  if (body !== response.body) {
    response = new Response(body, { headers: { "Content-Type": "application/wasm" } });
  }
  if (WebAssembly.compileStreaming && response.headers.get("Content-Type") === "application/wasm") {
    return WebAssembly.compileStreaming(response);
  }
  return WebAssembly.compile(await response.arrayBuffer());
}

async function loadWindowStyles() {
  const href = new URL("./app/window-host.css", import.meta.url).href;
  if ([...document.styleSheets].some(sheet => sheet.href === href)) return;
  await new Promise((resolve, reject) => {
    const link = document.createElement("link");
    link.rel = "stylesheet";
    link.href = href;
    link.onload = resolve;
    link.onerror = () => {
      link.remove();
      reject(new Error(`Could not load ${href}`));
    };
    document.head.append(link);
  });
}

async function loadWindowHost() {
  const [{ createWindowHost }] = await Promise.all([
    import("./app/window-host.js"),
    loadWindowStyles(),
  ]);
  return createWindowHost;
}

// Only prepare reusable resources. Each mount gets a new WASI instance and window host.
export async function prepareApp({ module, windowMode = "auto", version, signal } = {}) {
  signal?.throwIfAborted();
  const loader = import("./app/instantiate.js");
  const [compiled, manifest, { defaultBrowserSetup }, { instantiate }, hostFactory] = await Promise.all([
    module != null
      ? compileModule(module, version, signal)
      : loader.then(({ MODULE_PATH }) => compileModule(`./app/${MODULE_PATH}`, version, signal)),
    fetchManifest(version),
    import("./app/platforms/browser.js"),
    loader,
    windowMode === "desktop" ? loadWindowHost() : null,
  ]);
  const modules = new Set(WebAssembly.Module.imports(compiled).map(item => item.module));
  const desktop = modules.has("nativeapi_window");
  if (windowMode !== "auto" && windowMode !== (desktop ? "desktop" : "single")) {
    throw new Error(`Window mode '${windowMode}' does not match this Wasm build`);
  }
  // Resolve only the adapters imported by this binary. Older NativeAPI builds
  // may ship the window adapter alone.
  const [createWindowHost, clipboard, fileDialog] = await Promise.all([
    desktop ? hostFactory ?? loadWindowHost() : null,
    modules.has("nativeapi_clipboard") ? import("./app/clipboard-host.js") : null,
    modules.has("nativeapi_file_dialog") ? import("./app/file-dialog-host.js") : null,
  ]);
  signal?.throwIfAborted();
  const resources = { compiled, manifest, defaultBrowserSetup, instantiate, createWindowHost, clipboard, fileDialog, windowMode };
  return { mount: mountApp.bind(null, resources) };
}

let activeUnmount;

export async function startApp(options = {}) {
  const app = await prepareApp(options);
  return app.mount(options);
}

async function mountApp(
  { compiled, manifest, defaultBrowserSetup, instantiate, createWindowHost, clipboard, fileDialog, windowMode },
  { root = document.getElementById("swiftui-root"), beforeMount, signal, embedded = false, initialWindow, onEmpty } = {},
) {
  if (!(root instanceof HTMLElement)) throw new Error("CrossSwift requires a root element");
  signal?.throwIfAborted();
  const options = await defaultBrowserSetup({ module: compiled });
  const host = createWindowHost?.(root, { floating: windowMode === "desktop" });
  const clipboardHost = clipboard?.createClipboardHost();
  const fileDialogHost = fileDialog?.createFileDialogHost();
  if (host || clipboardHost || fileDialogHost) {
    options.addToCoreImports = imports => {
      if (host) imports.nativeapi_window = host.imports;
      if (clipboardHost) imports.nativeapi_clipboard = clipboardHost.imports;
      if (fileDialogHost) imports.nativeapi_file_dialog = fileDialogHost.imports;
    };
    // PackageToJS runs Swift main immediately after WASI initialization.
    const initialize = options.wasi.initialize.bind(options.wasi);
    options.wasi.initialize = instance => {
      initialize(instance);
      if (host) {
        host.attach(instance);
        window.__crossSwiftUIWindowHost = host;
      }
      clipboardHost?.attach(instance);
      fileDialogHost?.attach(instance);
    };
  }

  signal?.throwIfAborted();
  await beforeMount?.();
  signal?.throwIfAborted();
  if (beforeMount) activeUnmount?.();
  if (activeUnmount || window.__crossSwiftUIRoot || window.__crossSwiftUIHotReload) {
    throw new Error("A Swift app is already mounted in this document");
  }
  window.__crossSwiftUIRoot = root;
  window.__crossSwiftUIResources = manifest ?? {};
  window.__crossSwiftUIPresentation = {
    embedded, floating: windowMode === "desktop", initialWindow,
    onEmpty: () => queueMicrotask(() => {
      if (activeUnmount === unmount) onEmpty?.();
    }),
  };
  const unmount = () => {
    if (activeUnmount !== unmount) return;
    activeUnmount = undefined;
    try {
      window.__crossSwiftUIHotReload?.unmount();
    } finally {
      fileDialogHost?.dispose();
      clipboardHost?.dispose();
      host?.dispose();
      delete window.__crossSwiftUIWindowHost;
      delete window.__crossSwiftUIRoot;
      delete window.__crossSwiftUIResources;
      delete window.__crossSwiftUIPresentation;
    }
  };
  activeUnmount = unmount;
  try {
    await instantiate(options);
    signal?.throwIfAborted();
    return {
      unmount,
      openWindow(id) {
        return activeUnmount === unmount && window.__crossSwiftUIHotReload.openWindow(id);
      },
    };
  } catch (error) {
    unmount();
    throw error;
  }
}
