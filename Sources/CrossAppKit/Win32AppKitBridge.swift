#if os(Windows)
  import CoreGraphics
  import Foundation
  import WinSDK

  /// Thin Win32 helpers for capabilities `NativeAPI` does not expose yet (tracked in
  /// nativeapi-core #249 "missing primitives", #250 "new system modules" and #251
  /// "keyboard/text/font/window metrics"). Every helper here is a listed gap — running
  /// application control, AUMID / UI language list, recycle bin, open-with-app, mouse
  /// tracking session, key translation, window cursors and file icons — and must be
  /// deleted once the corresponding NativeAPI API ships (`specs/architecture.md` §4.2
  /// forbids a second channel for a capability Layer 1 already has). Clipboard, frameless
  /// chrome, click-through, frame insets, focus hand-off, modifier polling, field-editor
  /// probing and GDI font metrics have already moved to `NativeAPI`.
  package enum _Win32AppKit {
    // MARK: - UTF-16 & Dynamic Proc Helpers

    private static func wideArray(_ s: String) -> [WCHAR] {
      Array(s.utf16) + [0]
    }

    private static func stringFromWide(_ ptr: UnsafePointer<WCHAR>) -> String {
      String(decodingCString: ptr, as: UTF16.self)
    }

    private static func normalizeWinPath(_ path: String) -> String {
      var s = path.replacingOccurrences(of: "/", with: "\\")
      if s.count >= 3, s.first == "\\" {
        let chars = Array(s)
        if chars[1].isLetter && chars[2] == ":" {
          s.removeFirst()
        }
      }
      return s
    }

    private static func loadProc<Fn>(_ dll: String, _ name: String, as type: Fn.Type) -> Fn? {
      let mod: HMODULE? = wideArray(dll).withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return nil }
        return GetModuleHandleW(base) ?? LoadLibraryW(base)
      }
      guard let mod else { return nil }
      guard let raw = name.withCString({ GetProcAddress(mod, $0) }) else { return nil }
      return unsafeBitCast(raw, to: type)
    }

    // MARK: - Thread & Process Identity

    package static func currentThreadID() -> UInt32 {
      UInt32(GetCurrentThreadId())
    }

    package static func currentPID() -> UInt32 {
      UInt32(GetCurrentProcessId())
    }

    package static func setApplicationIdentifier(_ identifier: String) {
      guard !identifier.isEmpty else { return }
      typealias SetAUMIDFn = @convention(c) (UnsafePointer<WCHAR>?) -> HRESULT
      guard let fn = loadProc(
        "shell32.dll", "SetCurrentProcessExplicitAppUserModelID", as: SetAUMIDFn.self
      ) else { return }
      let wide = wideArray(identifier)
      wide.withUnsafeBufferPointer { buf in
        _ = fn(buf.baseAddress)
      }
    }

    package static func preferredUILanguages() -> [String] {
      var numLangs: ULONG = 0
      var bufLen: ULONG = 0
      var result: [String] = []
      if GetUserPreferredUILanguages(0x0008 /* MUI_LANGUAGE_NAME */, &numLangs, nil, &bufLen),
        bufLen > 0
      {
        var buf = [WCHAR](repeating: 0, count: Int(bufLen))
        if GetUserPreferredUILanguages(0x0008 /* MUI_LANGUAGE_NAME */, &numLangs, &buf, &bufLen) {
          var idx = 0
          while idx < buf.count && buf[idx] != 0 {
            var end = idx
            while end < buf.count && buf[end] != 0 { end += 1 }
            let item = String(decoding: buf[idx..<end], as: UTF16.self)
            if !item.isEmpty { result.append(item) }
            idx = end + 1
          }
        }
      }
      if result.isEmpty {
        let maxLen = 85  // LOCALE_NAME_MAX_LENGTH
        var loc = [WCHAR](repeating: 0, count: maxLen)
        if GetUserDefaultLocaleName(&loc, Int32(maxLen)) > 0, loc[0] != 0 {
          let s = loc.withUnsafeBufferPointer { buf in
            buf.baseAddress.map(stringFromWide) ?? ""
          }
          if !s.isEmpty { result.append(s) }
        }
      }
      return result
    }

    package static func emptyRecycleBin() -> Bool {
      typealias EmptyFn = @convention(c) (HWND?, UnsafePointer<WCHAR>?, DWORD) -> HRESULT
      guard let fn = loadProc("shell32.dll", "SHEmptyRecycleBinW", as: EmptyFn.self) else {
        return false
      }
      // SHERB_NOCONFIRMATION (1) | SHERB_NOPROGRESSUI (2) | SHERB_NOSOUND (4)
      let hr = fn(nil, nil, 0x00000007)
      let eUnexpected = HRESULT(bitPattern: 0x8000FFFF)
      return hr >= 0 || hr == eUnexpected
    }

    // MARK: - Windows & Processes

    package static func frontmostPID() -> UInt32 {
      guard let fg = GetForegroundWindow() else { return 0 }
      var pid: DWORD = 0
      _ = GetWindowThreadProcessId(fg, &pid)
      return UInt32(pid)
    }

    package static func frontmostRealPID() -> UInt32 {
      if let fg = GetForegroundWindow(), _crossIsRealAppWindow(fg) {
        var pid: DWORD = 0
        _ = GetWindowThreadProcessId(fg, &pid)
        if pid != 0 { return UInt32(pid) }
      }
      for entry in _crossEnumTopWindows() where !entry.isMinimized && entry.pid != 0 {
        return entry.pid
      }
      return 0
    }

    package static func enumGUIPids() -> [UInt32] {
      var pids: [UInt32] = []
      for entry in _crossEnumTopWindows() where entry.pid != 0 {
        if !pids.contains(entry.pid) { pids.append(entry.pid) }
      }
      return pids
    }

    package static func processInfo(pid: UInt32) -> (exePath: String, title: String)? {
      guard pid != 0 else { return nil }
      guard let hProc = OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION), false, DWORD(pid)) else {
        return nil
      }
      defer { _ = CloseHandle(hProc) }
      var buf = [WCHAR](repeating: 0, count: Int(MAX_PATH) * 2)
      var sz = DWORD(buf.count)
      guard QueryFullProcessImageNameW(hProc, 0, &buf, &sz) else { return nil }
      let exePath = String(decoding: buf[0..<Int(sz)], as: UTF16.self)

      var title = ""
      for entry in _crossEnumTopWindows() where entry.pid == pid {
        if let t = _crossWindowTitle(entry.hwnd), !t.isEmpty {
          title = t
          break
        }
      }
      return (exePath, title)
    }

    package static func activatePID(_ pid: UInt32) -> Bool {
      _crossActivatePID(pid)
    }

    package static func hidePID(_ pid: UInt32) -> Bool {
      _crossHidePID(pid)
    }

    package static func terminatePID(_ pid: UInt32, force: Bool) -> Bool {
      guard pid != 0 else { return false }
      if !force {
        final class CloseCtx {
          let targetPID: DWORD
          var sent = 0
          init(_ pid: DWORD) { self.targetPID = pid }
        }
        let ctx = CloseCtx(DWORD(pid))
        let raw = Unmanaged.passUnretained(ctx).toOpaque()
        _ = EnumWindows({ hwnd, lp -> WindowsBool in
          guard let hwnd, let p = UnsafeRawPointer(bitPattern: Int(lp)) else { return true }
          let c = Unmanaged<CloseCtx>.fromOpaque(p).takeUnretainedValue()
          var wpid: DWORD = 0
          _ = GetWindowThreadProcessId(hwnd, &wpid)
          if wpid == c.targetPID && IsWindowVisible(hwnd) {
            _ = PostMessageW(hwnd, UINT(WM_CLOSE), 0, 0)
            c.sent += 1
          }
          return true
        }, LPARAM(Int(bitPattern: raw)))
        if ctx.sent > 0 { return true }
      }
      guard let hProc = OpenProcess(DWORD(PROCESS_TERMINATE), false, DWORD(pid)) else { return false }
      defer { _ = CloseHandle(hProc) }
      return TerminateProcess(hProc, 0)
    }

    /// Quotes a single argument per Windows `CommandLineToArgvW` / MSVC CRT rules,
    /// properly escaping embedded double quotes and runs of backslashes before `"` or end-of-string.
    package static func quoteWindowsCommandLineArgument(_ argument: String) -> String {
      var out = "\""
      out.reserveCapacity(argument.count + 4)
      var pendingBackslashes = 0
      for scalar in argument.unicodeScalars {
        if scalar == "\\" {
          pendingBackslashes += 1
        } else if scalar == "\"" {
          if pendingBackslashes > 0 {
            out.append(String(repeating: "\\", count: pendingBackslashes * 2))
            pendingBackslashes = 0
          }
          out.append("\\\"")
        } else {
          if pendingBackslashes > 0 {
            out.append(String(repeating: "\\", count: pendingBackslashes))
            pendingBackslashes = 0
          }
          out.unicodeScalars.append(scalar)
        }
      }
      if pendingBackslashes > 0 {
        out.append(String(repeating: "\\", count: pendingBackslashes * 2))
      }
      out.append("\"")
      return out
    }

    package static func openWithApp(_ appPath: String, argument: String) -> Bool {
      guard !appPath.isEmpty else { return false }
      let verb = wideArray("open")
      let app = wideArray(appPath)
      let quotedArg = argument.isEmpty ? "" : quoteWindowsCommandLineArgument(argument)
      let argWide = wideArray(quotedArg)
      let res: HINSTANCE? = verb.withUnsafeBufferPointer { vBuf in
        app.withUnsafeBufferPointer { aBuf in
          if quotedArg.isEmpty {
            return ShellExecuteW(nil, vBuf.baseAddress, aBuf.baseAddress, nil, nil, SW_SHOWNORMAL)
          }
          return argWide.withUnsafeBufferPointer { pBuf in
            ShellExecuteW(nil, vBuf.baseAddress, aBuf.baseAddress, pBuf.baseAddress, nil, SW_SHOWNORMAL)
          }
        }
      }
      guard let res else { return false }
      return Int(bitPattern: res) > 32
    }

    /// Drains pending window messages once on the calling (UI) thread. Used to complete
    /// `NativeAPI` callbacks that are dispatched to the UI thread's message queue while a
    /// synchronous AppKit API is waiting on them (for example `NSPasteboard` reads).
    package static func pumpPendingWindowMessages() {
      var msg = MSG()
      while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
        if msg.message == UINT(WM_QUIT) {
          PostQuitMessage(Int32(msg.wParam))
          return
        }
        _ = TranslateMessage(&msg)
        _ = DispatchMessageW(&msg)
      }
    }

    package static func pumpMouseTrackingStep() -> (eventKind: Int32, screenX: Double, screenY: Double)? {
      func curPos() -> (Double, Double) {
        var pt = POINT()
        _ = GetCursorPos(&pt)
        return (Double(pt.x), Double(pt.y))
      }
      if (GetAsyncKeyState(VK_LBUTTON) & Int16(bitPattern: 0x8000)) == Int16(0) {
        let p = curPos()
        return (2, p.0, p.1)
      }
      _ = MsgWaitForMultipleObjectsEx(0, nil, 12, DWORD(QS_ALLINPUT), DWORD(MWMO_INPUTAVAILABLE))
      var reported: Int32 = 0
      var msg = MSG()
      while PeekMessageW(&msg, nil, 0, 0, UINT(PM_REMOVE)) {
        if msg.message == UINT(WM_QUIT) {
          PostQuitMessage(Int32(msg.wParam))
          let p = curPos()
          return (2, p.0, p.1)
        }
        if msg.message == UINT(WM_LBUTTONUP) || msg.message == UINT(WM_NCLBUTTONUP)
          || msg.message == UINT(WM_CANCELMODE)
        {
          _ = TranslateMessage(&msg)
          _ = DispatchMessageW(&msg)
          let p = curPos()
          return (2, p.0, p.1)
        }
        if msg.message == UINT(WM_MOUSEMOVE) || msg.message == UINT(WM_NCMOUSEMOVE) {
          reported = 1
        }
        _ = TranslateMessage(&msg)
        _ = DispatchMessageW(&msg)
      }
      let p = curPos()
      if (GetAsyncKeyState(VK_LBUTTON) & Int16(bitPattern: 0x8000)) == Int16(0) {
        reported = 2
      }
      return reported != 0 ? (reported, p.0, p.1) : nil
    }

    // MARK: - Keyboard Layout & Cursor

    package static func translateVKToUTF8(
      vk: UInt32,
      scanCode: UInt32,
      modifierFlags: UInt32,
      hkl: UInt64,
      ignoreMode: Int32
    ) -> (text: String, isDead: Bool) {
      guard vk > 0 && vk <= 0xFF else { return ("", false) }
      let layout: HKL? =
        hkl != 0
        ? UnsafeMutableRawPointer(bitPattern: UInt(truncatingIfNeeded: hkl))?.assumingMemoryBound(to: HKL__.self)
        : GetKeyboardLayout(0)
      var sc = UINT(scanCode)
      if sc == 0 {
        sc = MapVirtualKeyExW(UINT(vk), 4 /* MAPVK_VK_TO_VSC_EX */, layout)
        if sc == 0 { sc = MapVirtualKeyExW(UINT(vk), 0 /* MAPVK_VK_TO_VSC */, layout) }
      }

      var keyState = [BYTE](repeating: 0, count: 256)
      let hasCaps = (modifierFlags & (1 << 16)) != 0
      let hasShift = (modifierFlags & (1 << 17)) != 0
      let hasCtrl = (modifierFlags & (1 << 18)) != 0
      let hasAlt = (modifierFlags & (1 << 19)) != 0

      if ignoreMode == 0 {
        if hasShift {
          keyState[Int(VK_SHIFT)] = 0x80
          keyState[Int(VK_LSHIFT)] = 0x80
        }
        if hasCaps { keyState[Int(VK_CAPITAL)] = 0x01 }
        if hasCtrl {
          keyState[Int(VK_CONTROL)] = 0x80
          keyState[Int(VK_LCONTROL)] = 0x80
        }
        if hasAlt {
          keyState[Int(VK_MENU)] = 0x80
          keyState[Int(VK_LMENU)] = 0x80
        }
      } else if ignoreMode == 1 {
        if hasShift {
          keyState[Int(VK_SHIFT)] = 0x80
          keyState[Int(VK_LSHIFT)] = 0x80
        }
      }

      let noStateChangeFlag: UINT = 0x0004
      var wbuf = [WCHAR](repeating: 0, count: 16)
      var res = ToUnicodeEx(UINT(vk), sc, &keyState, &wbuf, 16, noStateChangeFlag, layout)
      if res == 0 && ignoreMode == 0 && hasAlt && !hasCtrl {
        keyState[Int(VK_MENU)] = 0
        keyState[Int(VK_LMENU)] = 0
        res = ToUnicodeEx(UINT(vk), sc, &keyState, &wbuf, 16, noStateChangeFlag, layout)
      }
      if res < 0 {
        let s = wbuf[0] != 0 ? String(decoding: [wbuf[0]], as: UTF16.self) : ""
        return (s, true)
      }
      guard res > 0 else { return ("", false) }
      let count = min(Int(res), 16)
      return (String(decoding: wbuf[0..<count], as: UTF16.self), false)
    }

    package static func setCursor(kind: Int) {
      let idVal: UInt
      switch kind {
      case 1: idVal = 32513  // IDC_IBEAM
      case 2: idVal = 32649  // IDC_HAND
      case 3: idVal = 32515  // IDC_CROSS
      case 4: idVal = 32644  // IDC_SIZEWE
      case 5: idVal = 32645  // IDC_SIZENS
      default: idVal = 32512  // IDC_ARROW
      }
      if let cur = LoadCursorW(nil, UnsafePointer<WCHAR>(bitPattern: idVal)) {
        _ = SetCursor(cur)
      }
    }

    // MARK: - File Icons (HICON -> DIB -> Pure-Swift PNG)

    private static func pngFromHBitmap(_ hbmp: HBITMAP) -> Data? {
      var bm = BITMAP()
      guard GetObjectW(hbmp, Int32(MemoryLayout<BITMAP>.size), &bm) != 0,
        bm.bmWidth > 0, bm.bmHeight != 0
      else { return nil }
      let w = Int(bm.bmWidth)
      let h = abs(Int(bm.bmHeight))
      var bmi = BITMAPINFO()
      bmi.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
      bmi.bmiHeader.biWidth = LONG(w)
      bmi.bmiHeader.biHeight = LONG(-h)  // top-down
      bmi.bmiHeader.biPlanes = 1
      bmi.bmiHeader.biBitCount = 32
      bmi.bmiHeader.biCompression = DWORD(BI_RGB)

      var bgra = [UInt8](repeating: 0, count: w * h * 4)
      guard let hdc = GetDC(nil) else { return nil }
      defer { _ = ReleaseDC(nil, hdc) }
      let lines = bgra.withUnsafeMutableBytes { raw in
        GetDIBits(hdc, hbmp, 0, UINT(h), raw.baseAddress, &bmi, UINT(DIB_RGB_COLORS))
      }
      guard lines > 0 else { return nil }
      var anyAlpha = false
      if bm.bmBitsPixel == 32 {
        var i = 3
        while i < bgra.count {
          if bgra[i] != 0 {
            anyAlpha = true
            break
          }
          i += 4
        }
      }
      if !anyAlpha {
        var i = 3
        while i < bgra.count {
          bgra[i] = 255
          i += 4
        }
      }
      let encoded = CrossImageCodec.encodePNG(bgra: bgra, width: w, height: h)
      return encoded.isEmpty ? nil : encoded
    }

    private static func pngFromHIcon(_ hicon: HICON) -> Data? {
      var ii = ICONINFO()
      guard GetIconInfo(hicon, &ii) else { return nil }
      defer {
        if let c = ii.hbmColor { _ = DeleteObject(c) }
        if let m = ii.hbmMask { _ = DeleteObject(m) }
      }
      if let hColor = ii.hbmColor {
        return pngFromHBitmap(hColor)
      }
      return nil
    }

    package static func fileIconPNG(path: String, sizePx: Int = 64) -> Data? {
      let norm = normalizeWinPath(path)
      guard !norm.isEmpty else { return nil }
      let reqPx = max(16, min(256, sizePx > 0 ? sizePx : 64))
      let wide = wideArray(norm)
      let attrs = wide.withUnsafeBufferPointer { GetFileAttributesW($0.baseAddress) }
      let exists = (attrs != DWORD.max /* INVALID_FILE_ATTRIBUTES */)
      let lower = norm.lowercased()

      // 1. Direct PE/.ico icon extraction via PrivateExtractIconsW.
      if exists && (lower.hasSuffix(".exe") || lower.hasSuffix(".dll") || lower.hasSuffix(".ico")) {
        typealias ExtractFn = @convention(c) (
          UnsafePointer<WCHAR>?, Int32, Int32, Int32,
          UnsafeMutablePointer<HICON?>?, UnsafeMutablePointer<UINT>?, UINT, UINT
        ) -> UINT
        if let fn = loadProc("user32.dll", "PrivateExtractIconsW", as: ExtractFn.self) {
          var hIcon: HICON?
          let n = wide.withUnsafeBufferPointer { buf in
            fn(buf.baseAddress, 0, Int32(reqPx), Int32(reqPx), &hIcon, nil, 1, 0)
          }
          if n > 0, let icon = hIcon {
            defer { _ = DestroyIcon(icon) }
            if let png = pngFromHIcon(icon) { return png }
          }
        }
      }

      // 2. Shell file icon via SHGetFileInfoW (handles files, folders, and virtual extensions).
      var sfi = SHFILEINFOW()
      var flags = UINT(SHGFI_ICON | (reqPx > 20 ? SHGFI_LARGEICON : SHGFI_SMALLICON))
      let sfiAttrs = exists ? attrs : DWORD(FILE_ATTRIBUTE_NORMAL)
      if !exists { flags |= UINT(SHGFI_USEFILEATTRIBUTES) }
      let ok = wide.withUnsafeBufferPointer { buf in
        SHGetFileInfoW(buf.baseAddress, sfiAttrs, &sfi, UINT(MemoryLayout<SHFILEINFOW>.size), flags)
      }
      if ok != 0, let icon = sfi.hIcon {
        defer { _ = DestroyIcon(icon) }
        return pngFromHIcon(icon)
      }
      return nil
    }
  }
#endif
