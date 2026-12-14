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

// Compile before replacing a live app so a bad rebuild leaves it running.
async function compileModule(source, version, signal) {
  if (source instanceof WebAssembly.Module) return source;
  const url = new URL(source, import.meta.url);
  if (version != null) url.searchParams.set("t", version);
  let response = await fetch(url, { signal, cache: version == null ? "default" : "no-store" });
  if (!response.ok) throw new Error(`Failed to fetch ${url.pathname}: HTTP ${response.status}`);
  // Static hosts may serve a .gz file as opaque bytes or decode it via Content-Encoding.
  if (url.pathname.endsWith(".gz") && !response.headers.get("Content-Encoding")?.includes("gzip")) {
    response = new Response(response.body.pipeThrough(new DecompressionStream("gzip")), {
      headers: { "Content-Type": "application/wasm" },
    });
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

let activeUnmount;

/**
 * Start one Swift app in this document. Relative module paths resolve against
 * crossswift.js. The default window mode follows the compiled app's imports.
 */
export async function startApp({
  root = document.getElementById("swiftui-root"),
  module,
  windowMode = "auto",
  version,
  beforeMount,
  signal,
  embedded = false,
  initialWindow,
  onEmpty,
} = {}) {
  if (!(root instanceof HTMLElement)) throw new Error("CrossSwift requires a root element");
  signal?.throwIfAborted();
  const { instantiate, MODULE_PATH } = await import("./app/instantiate.js");
  const [compiled, manifest, { defaultBrowserSetup }] = await Promise.all([
    compileModule(module ?? `./app/${MODULE_PATH}`, version, signal),
    fetchManifest(version),
    import("./app/platforms/browser.js"),
  ]);
  const desktop = WebAssembly.Module.imports(compiled).some(item => item.module === "nativeapi_window");
  if (windowMode !== "auto" && windowMode !== (desktop ? "desktop" : "single")) {
    throw new Error(`Window mode '${windowMode}' does not match this Wasm build`);
  }
  const options = await defaultBrowserSetup({ module: compiled });
  let host;
  if (desktop) {
    const [{ createWindowHost }] = await Promise.all([
      import("./app/window-host.js"),
      loadWindowStyles(),
    ]);
    host = createWindowHost(root, { floating: windowMode === "desktop" });
    options.addToCoreImports = imports => { imports.nativeapi_window = host.imports; };
    // PackageToJS runs Swift main immediately after WASI initialization.
    const initialize = options.wasi.initialize.bind(options.wasi);
    options.wasi.initialize = instance => {
      initialize(instance);
      host.attach(instance);
      window.__crossSwiftUIWindowHost = host;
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
