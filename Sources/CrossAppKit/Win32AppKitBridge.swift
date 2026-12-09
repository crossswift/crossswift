#if os(Windows)
  import Foundation
  import WinSDK

  /// Pure-Swift Win32 bridge over `WinSDK` replacing `CAppKitWindows` across
  /// `CrossAppKit`, `CrossFoundation`, and `CrossSwiftUI/Desktop`.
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

    private static func dwmGetWindowAttribute(
      _ hwnd: HWND, _ attr: DWORD, _ pv: UnsafeMutableRawPointer, _ cb: DWORD
    ) -> HRESULT {
      typealias DwmGetFn = @convention(c) (HWND?, DWORD, UnsafeMutableRawPointer?, DWORD) -> HRESULT
      guard let fn = loadProc("dwmapi.dll", "DwmGetWindowAttribute", as: DwmGetFn.self) else {
        return HRESULT(bitPattern: 0x80004005)
      }
      return fn(hwnd, attr, pv, cb)
    }

    private static func dwmSetWindowAttribute(
      _ hwnd: HWND, _ attr: DWORD, _ pv: UnsafeRawPointer, _ cb: DWORD
    ) -> HRESULT {
      typealias DwmSetFn = @convention(c) (HWND?, DWORD, UnsafeRawPointer?, DWORD) -> HRESULT
      guard let fn = loadProc("dwmapi.dll", "DwmSetWindowAttribute", as: DwmSetFn.self) else {
        return HRESULT(bitPattern: 0x80004005)
      }
      return fn(hwnd, attr, pv, cb)
    }

    private static func isRealAppWindow(_ hwnd: HWND) -> Bool {
      guard IsWindowVisible(hwnd) else { return false }
      let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE)
      if (ex & LONG_PTR(WS_EX_TOOLWINDOW)) != 0 { return false }
      let owner = GetWindow(hwnd, UINT(GW_OWNER))
      if owner != nil && (ex & LONG_PTR(WS_EX_APPWINDOW)) == 0 { return false }
      var cloaked: Int32 = 0
      let hr = withUnsafeMutableBytes(of: &cloaked) { raw in
        dwmGetWindowAttribute(hwnd, 14 /* DWMWA_CLOAKED */, raw.baseAddress!, DWORD(MemoryLayout<Int32>.size))
      }
      if hr >= 0 && cloaked != 0 { return false }
      var cls = [WCHAR](repeating: 0, count: 64)
      let n = GetClassNameW(hwnd, &cls, 63)
      if n > 0 {
        let name = String(decoding: cls[0..<Int(n)], as: UTF16.self)
        if name == "Progman" || name == "WorkerW" || name == "Shell_TrayWnd"
          || name == "Shell_SecondaryTrayWnd"
        {
          return false
        }
      }
      return true
    }

    package static func frontmostPID() -> UInt32 {
      guard let fg = GetForegroundWindow() else { return 0 }
      var pid: DWORD = 0
      _ = GetWindowThreadProcessId(fg, &pid)
      return UInt32(pid)
    }

    package static func frontmostRealPID() -> UInt32 {
      if let fg = GetForegroundWindow(), isRealAppWindow(fg) {
        var pid: DWORD = 0
        _ = GetWindowThreadProcessId(fg, &pid)
        if pid != 0 { return UInt32(pid) }
      }
      var found: DWORD = 0
      withUnsafeMutablePointer(to: &found) { ptr in
        _ = EnumWindows({ hwnd, lp -> WindowsBool in
          guard let hwnd else { return true }
          if !_Win32AppKit.isRealAppWindow(hwnd) || IsIconic(hwnd) { return true }
          var pid: DWORD = 0
          _ = GetWindowThreadProcessId(hwnd, &pid)
          if pid != 0, let out = UnsafeMutablePointer<DWORD>(bitPattern: Int(lp)) {
            out.pointee = pid
            return false
          }
          return true
        }, LPARAM(Int(bitPattern: ptr)))
      }
      return UInt32(found)
    }

    package static func enumGUIPids() -> [UInt32] {
      final class Box { var pids: [UInt32] = [] }
      let box = Box()
      let raw = Unmanaged.passUnretained(box).toOpaque()
      _ = EnumWindows({ hwnd, lp -> WindowsBool in
        guard let hwnd, let p = UnsafeRawPointer(bitPattern: Int(lp)) else { return true }
        guard _Win32AppKit.isRealAppWindow(hwnd) else { return true }
        var pid: DWORD = 0
        _ = GetWindowThreadProcessId(hwnd, &pid)
        if pid != 0 {
          let b = Unmanaged<Box>.fromOpaque(p).takeUnretainedValue()
          let u = UInt32(pid)
          if !b.pids.contains(u) { b.pids.append(u) }
        }
        return true
      }, LPARAM(Int(bitPattern: raw)))
      return box.pids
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

      final class TitleCtx {
        let targetPID: DWORD
        var title: String = ""
        init(_ pid: DWORD) { self.targetPID = pid }
      }
      let ctx = TitleCtx(DWORD(pid))
      let raw = Unmanaged.passUnretained(ctx).toOpaque()
      _ = EnumWindows({ hwnd, lp -> WindowsBool in
        guard let hwnd, let p = UnsafeRawPointer(bitPattern: Int(lp)) else { return true }
        let c = Unmanaged<TitleCtx>.fromOpaque(p).takeUnretainedValue()
        var wpid: DWORD = 0
        _ = GetWindowThreadProcessId(hwnd, &wpid)
        guard wpid == c.targetPID && _Win32AppKit.isRealAppWindow(hwnd) else { return true }
        let len = GetWindowTextLengthW(hwnd)
        if len > 0 {
          var tbuf = [WCHAR](repeating: 0, count: Int(len) + 1)
          let got = GetWindowTextW(hwnd, &tbuf, len + 1)
          if got > 0 {
            c.title = String(decoding: tbuf[0..<Int(got)], as: UTF16.self)
            return false
          }
        }
        return true
      }, LPARAM(Int(bitPattern: raw)))
      return (exePath, ctx.title)
    }

    package static func activatePID(_ pid: UInt32) -> Bool {
      guard pid != 0 else { return false }
      final class FindCtx {
        let targetPID: DWORD
        var found: HWND?
        init(_ pid: DWORD) { self.targetPID = pid }
      }
      let ctx = FindCtx(DWORD(pid))
      let raw = Unmanaged.passUnretained(ctx).toOpaque()
      _ = EnumWindows({ hwnd, lp -> WindowsBool in
        guard let hwnd, let p = UnsafeRawPointer(bitPattern: Int(lp)) else { return true }
        let c = Unmanaged<FindCtx>.fromOpaque(p).takeUnretainedValue()
        var wpid: DWORD = 0
        _ = GetWindowThreadProcessId(hwnd, &wpid)
        if wpid == c.targetPID && _Win32AppKit.isRealAppWindow(hwnd) {
          c.found = hwnd
          return false
        }
        return true
      }, LPARAM(Int(bitPattern: raw)))
      guard let target = ctx.found else { return false }
      if IsIconic(target) { _ = ShowWindow(target, SW_RESTORE) }
      let fg = GetForegroundWindow()
      if fg == target { return true }
      let fgThread = fg.map { GetWindowThreadProcessId($0, nil) } ?? 0
      let targetThread = GetWindowThreadProcessId(target, nil)
      let curThread = GetCurrentThreadId()
      if fgThread != 0 && fgThread != curThread { _ = AttachThreadInput(curThread, fgThread, true) }
      if targetThread != 0 && targetThread != curThread && targetThread != fgThread {
        _ = AttachThreadInput(curThread, targetThread, true)
      }
      var unlock = INPUT()
      unlock.type = DWORD(INPUT_KEYBOARD)
      unlock.ki = KEYBDINPUT(
        wVk: 0xFF,
        wScan: 0,
        dwFlags: DWORD(KEYEVENTF_KEYUP),
        time: 0,
        dwExtraInfo: 0
      )
      _ = SendInput(1, &unlock, Int32(MemoryLayout<INPUT>.size))
      _ = BringWindowToTop(target)
      let ok = SetForegroundWindow(target)
      _ = SetActiveWindow(target)
      if targetThread != 0 && targetThread != curThread && targetThread != fgThread {
        _ = AttachThreadInput(curThread, targetThread, false)
      }
      if fgThread != 0 && fgThread != curThread { _ = AttachThreadInput(curThread, fgThread, false) }
      return ok || GetForegroundWindow() == target
    }

    package static func hidePID(_ pid: UInt32) -> Bool {
      guard pid != 0 else { return false }
      final class HideCtx {
        let targetPID: DWORD
        var count = 0
        init(_ pid: DWORD) { self.targetPID = pid }
      }
      let ctx = HideCtx(DWORD(pid))
      let raw = Unmanaged.passUnretained(ctx).toOpaque()
      _ = EnumWindows({ hwnd, lp -> WindowsBool in
        guard let hwnd, let p = UnsafeRawPointer(bitPattern: Int(lp)) else { return true }
        let c = Unmanaged<HideCtx>.fromOpaque(p).takeUnretainedValue()
        var wpid: DWORD = 0
        _ = GetWindowThreadProcessId(hwnd, &wpid)
        if wpid == c.targetPID && _Win32AppKit.isRealAppWindow(hwnd) {
          _ = ShowWindow(hwnd, SW_MINIMIZE)
          c.count += 1
        }
        return true
      }, LPARAM(Int(bitPattern: raw)))
      return ctx.count > 0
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

    package static func openWithApp(_ appPath: String, argument: String) -> Bool {
      guard !appPath.isEmpty else { return false }
      let verb = wideArray("open")
      let app = wideArray(appPath)
      let quotedArg = argument.isEmpty ? "" : "\"\(argument)\""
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

    // MARK: - Font Metrics (GDI)

    package static func fontMetrics(
      family: String,
      size: Double,
      weight: Double
    ) -> (ascender: Double, descender: Double, capHeight: Double, xHeight: Double, leading: Double) {
      let fallback = (
        ascender: size * 0.85,
        descender: -size * 0.20,
        capHeight: size * 0.70,
        xHeight: size * 0.50,
        leading: size * 0.15
      )
      guard size > 0, let hdc = GetDC(nil) else { return fallback }
      defer { _ = ReleaseDC(nil, hdc) }

      var lf = LOGFONTW()
      lf.lfHeight = -Int32(max(1, Int((size * 64.0).rounded())))
      lf.lfWeight = Int32(max(100, min(900, Int(weight.rounded()))))
      lf.lfCharSet = BYTE(DEFAULT_CHARSET)
      lf.lfQuality = BYTE(CLEARTYPE_QUALITY)
      let resolvedFamily = family.isEmpty ? "Segoe UI" : family
      let faceUnits = Array(resolvedFamily.utf16.prefix(Int(LF_FACESIZE) - 1))
      withUnsafeMutablePointer(to: &lf.lfFaceName) { ptr in
        ptr.withMemoryRebound(to: WCHAR.self, capacity: Int(LF_FACESIZE)) { dst in
          for (idx, u) in faceUnits.enumerated() { dst[idx] = u }
          dst[faceUnits.count] = 0
        }
      }

      guard let hFont = CreateFontIndirectW(&lf) else { return fallback }
      defer { _ = DeleteObject(hFont) }
      let oldObj = SelectObject(hdc, hFont)
      defer { _ = SelectObject(hdc, oldObj) }

      var tm = TEXTMETRICW()
      guard GetTextMetricsW(hdc, &tm) else { return fallback }
      let scale = 1.0 / 64.0
      let asc = Double(tm.tmAscent) * scale
      let desc = -Double(tm.tmDescent) * scale
      let lead = max(0.0, Double(tm.tmExternalLeading) * scale)
      return (
        ascender: asc > 0 ? asc : fallback.ascender,
        descender: desc < 0 ? desc : fallback.descender,
        capHeight: size * 0.70,
        xHeight: size * 0.50,
        leading: lead
      )
    }

    // MARK: - Window Chrome, Insets, Focus & Mouse Tracking

    package static func windowApplyFrameless(_ hwndPtr: UnsafeMutableRawPointer, isFrameless: Bool) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      guard IsWindow(hwnd) else { return }
      guard isFrameless else { return }

      let style = GetWindowLongPtrW(hwnd, GWL_STYLE)
      let stripMask = LONG_PTR(
        WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_BORDER | WS_DLGFRAME
      )
      let strippedStyle = (style & ~stripMask) | LONG_PTR(bitPattern: 0x80000000 /* WS_POPUP */)
      var changed = false
      if strippedStyle != style {
        _ = SetWindowLongPtrW(hwnd, GWL_STYLE, strippedStyle)
        changed = true
      }

      let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE)
      let exStrip = LONG_PTR(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_STATICEDGE)
      let strippedEx = ex & ~exStrip
      if strippedEx != ex {
        _ = SetWindowLongPtrW(hwnd, GWL_EXSTYLE, strippedEx)
        changed = true
      }
      guard changed else { return }

      var policy: DWORD = 2  // DWMNCRP_ENABLED
      _ = withUnsafeBytes(of: &policy) { raw in
        dwmSetWindowAttribute(hwnd, 2 /* DWMWA_NCRENDERING_POLICY */, raw.baseAddress!, DWORD(raw.count))
      }
      var noneBorder: COLORREF = 0xFFFFFFFE
      _ = withUnsafeBytes(of: &noneBorder) { raw in
        dwmSetWindowAttribute(hwnd, 34, raw.baseAddress!, DWORD(raw.count))
      }
      var dontRound: Int32 = 1
      _ = withUnsafeBytes(of: &dontRound) { raw in
        dwmSetWindowAttribute(hwnd, 33, raw.baseAddress!, DWORD(raw.count))
      }
      let swpFlags = UINT(
        SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED | SWP_NOCOPYBITS
      )
      _ = SetWindowPos(hwnd, nil, 0, 0, 0, 0, swpFlags)
    }

    package static func windowSetClickThrough(_ hwndPtr: UnsafeMutableRawPointer, clickThrough: Bool) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      guard IsWindow(hwnd) else { return }
      let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE)
      let next = clickThrough ? (ex | LONG_PTR(WS_EX_TRANSPARENT)) : (ex & ~LONG_PTR(WS_EX_TRANSPARENT))
      if next != ex {
        _ = SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next)
      }
    }

    package static func windowFrameInsets(
      hwndPtr: UnsafeMutableRawPointer?,
      styleMask: UInt32,
      dpiScale: Double
    ) -> (left: Double, top: Double, right: Double, bottom: Double) {
      guard (styleMask & 1) != 0 else { return (0, 0, 0, 0) }
      var scale = dpiScale > 0 ? dpiScale : 1.0
      if let hwndPtr {
        let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
        if IsWindow(hwnd) {
          typealias GetDpiFn = @convention(c) (HWND?) -> UINT
          if let fn = loadProc("user32.dll", "GetDpiForWindow", as: GetDpiFn.self) {
            let winDpi = fn(hwnd)
            if winDpi > 0 { scale = Double(winDpi) / 96.0 }
          }
          if !IsIconic(hwnd) {
            let winStyle = GetWindowLongPtrW(hwnd, GWL_STYLE)
            if (winStyle & LONG_PTR(WS_CAPTION)) != 0 {
              var wr = RECT()
              var cr = RECT()
              var origin = POINT(x: 0, y: 0)
              if GetWindowRect(hwnd, &wr),
                GetClientRect(hwnd, &cr),
                ClientToScreen(hwnd, &origin)
              {
                let leftPx = origin.x - wr.left
                let topPx = origin.y - wr.top
                let rightPx = wr.right - (origin.x + cr.right)
                let bottomPx = wr.bottom - (origin.y + cr.bottom)
                if leftPx >= 0 && topPx >= 0 && rightPx >= 0 && bottomPx >= 0
                  && (leftPx > 0 || topPx > 0 || rightPx > 0 || bottomPx > 0)
                {
                  return (
                    Double(leftPx) / scale,
                    Double(topPx) / scale,
                    Double(rightPx) / scale,
                    Double(bottomPx) / scale
                  )
                }
              }
            }
          }
        }
      }

      var style = DWORD(WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU)
      if (styleMask & (1 << 2)) != 0 { style |= DWORD(WS_MINIMIZEBOX) }
      if (styleMask & (1 << 3)) != 0 { style |= DWORD(WS_THICKFRAME | WS_MAXIMIZEBOX) }
      let exStyle = DWORD(WS_EX_WINDOWEDGE)
      var r = RECT(left: 0, top: 0, right: 200, bottom: 200)
      let dpi = UINT(max(96, Int((scale * 96.0).rounded())))
      typealias AdjustFn = @convention(c) (UnsafeMutablePointer<RECT>?, DWORD, WindowsBool, DWORD, UINT) -> WindowsBool
      let ok: Bool
      if let fn = loadProc("user32.dll", "AdjustWindowRectExForDpi", as: AdjustFn.self) {
        ok = fn(&r, style, false, exStyle, dpi).boolValue
      } else {
        ok = AdjustWindowRectEx(&r, style, false, exStyle)
      }
      guard ok else { return (0, 0, 0, 0) }
      return (
        Double(-r.left) / scale,
        Double(-r.top) / scale,
        Double(r.right - 200) / scale,
        Double(r.bottom - 200) / scale
      )
    }

    package static func windowRelinquishFocus(_ hwndPtr: UnsafeMutableRawPointer) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      if GetForegroundWindow() == hwnd {
        _ = AllowSetForegroundWindow(GetCurrentProcessId())
      }
      if let focused = GetFocus(), focused == hwnd || IsChild(hwnd, focused) {
        _ = SetFocus(nil)
      }
    }

    package static func focusedHwnd() -> UnsafeMutableRawPointer? {
      GetFocus().map { UnsafeMutableRawPointer($0) }
    }

    package static func isEditHwnd(_ hwndPtr: UnsafeMutableRawPointer) -> Bool {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      guard IsWindow(hwnd) else { return false }
      var cls = [WCHAR](repeating: 0, count: 32)
      let n = GetClassNameW(hwnd, &cls, 31)
      guard n > 0 else { return false }
      let name = String(decoding: cls[0..<Int(n)], as: UTF16.self)
      return name.caseInsensitiveCompare("Edit") == .orderedSame || name.contains("RichEdit")
    }

    package static func focusHwnd(_ hwndPtr: UnsafeMutableRawPointer) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      if IsWindow(hwnd) { _ = SetFocus(hwnd) }
    }

    package static func editGetSelection(_ hwndPtr: UnsafeMutableRawPointer) -> (start: Int, length: Int) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      var s: DWORD = 0
      var e: DWORD = 0
      withUnsafeMutablePointer(to: &s) { sp in
        withUnsafeMutablePointer(to: &e) { ep in
          _ = SendMessageW(hwnd, 0x00B0 /* EM_GETSEL */, WPARAM(UInt(bitPattern: sp)), LPARAM(Int(bitPattern: ep)))
        }
      }
      return (Int(s), e >= s ? Int(e - s) : 0)
    }

    package static func editSetSelection(_ hwndPtr: UnsafeMutableRawPointer, start: Int, length: Int) {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      let end = length < 0 ? -1 : (start + length)
      _ = SendMessageW(hwnd, 0x00B1 /* EM_SETSEL */, WPARAM(max(0, start)), LPARAM(end))
    }

    package static func editHasIMEComposition(_ hwndPtr: UnsafeMutableRawPointer) -> Bool {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      typealias GetCtxFn = @convention(c) (HWND?) -> UnsafeMutableRawPointer?
      typealias GetCompFn = @convention(c) (UnsafeMutableRawPointer?, DWORD, UnsafeMutableRawPointer?, DWORD) -> Int32
      typealias RelCtxFn = @convention(c) (HWND?, UnsafeMutableRawPointer?) -> WindowsBool
      guard let getCtx = loadProc("imm32.dll", "ImmGetContext", as: GetCtxFn.self),
        let getComp = loadProc("imm32.dll", "ImmGetCompositionStringW", as: GetCompFn.self),
        let relCtx = loadProc("imm32.dll", "ImmReleaseContext", as: RelCtxFn.self),
        let imc = getCtx(hwnd)
      else { return false }
      let bytes = getComp(imc, 0x0008 /* GCS_COMPSTR */, nil, 0)
      _ = relCtx(hwnd, imc)
      return bytes > 0
    }

    package static func hwndGetText(_ hwndPtr: UnsafeMutableRawPointer) -> String {
      let hwnd = hwndPtr.assumingMemoryBound(to: HWND__.self)
      let len = GetWindowTextLengthW(hwnd)
      guard len > 0 else { return "" }
      var buf = [WCHAR](repeating: 0, count: Int(len) + 1)
      let got = GetWindowTextW(hwnd, &buf, len + 1)
      guard got > 0 else { return "" }
      return String(decoding: buf[0..<Int(got)], as: UTF16.self)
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

    package static func modifierFlags() -> UInt32 {
      var flags: UInt32 = 0
      let highBit = Int16(bitPattern: 0x8000)
      if (GetAsyncKeyState(VK_SHIFT) & highBit) != Int16(0) { flags |= (1 << 17) }
      if (GetAsyncKeyState(VK_CONTROL) & highBit) != Int16(0) { flags |= (1 << 18) }
      if (GetAsyncKeyState(VK_MENU) & highBit) != Int16(0) { flags |= (1 << 19) }
      if ((GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) & highBit) != Int16(0) {
        flags |= (1 << 20)
      }
      if (GetKeyState(VK_CAPITAL) & Int16(0x0001)) != Int16(0) { flags |= (1 << 16) }
      return flags
    }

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

    // MARK: - Clipboard (Win32 + Pure-Swift PNG/DIB)

    private static func openClipboardRetry() -> Bool {
      for _ in 0..<5 {
        if OpenClipboard(nil) { return true }
        Sleep(3)
      }
      return false
    }

    private static func registerClipboardFormat(_ name: String) -> UINT {
      wideArray(name).withUnsafeBufferPointer { buf in
        RegisterClipboardFormatW(buf.baseAddress)
      }
    }

    package static func clipboardGetText() -> String? {
      guard IsClipboardFormatAvailable(UINT(CF_UNICODETEXT)) else { return nil }
      guard openClipboardRetry() else { return nil }
      defer { _ = CloseClipboard() }
      guard let hData = GetClipboardData(UINT(CF_UNICODETEXT)),
        let ptr = GlobalLock(hData)
      else { return nil }
      defer { _ = GlobalUnlock(hData) }
      return stringFromWide(ptr.assumingMemoryBound(to: WCHAR.self))
    }

    package static func clipboardAddText(_ text: String) -> Bool {
      let wide = wideArray(text)
      guard openClipboardRetry() else { return false }
      defer { _ = CloseClipboard() }
      let bytes = wide.count * MemoryLayout<WCHAR>.size
      guard let hMem = GlobalAlloc(UINT(GMEM_MOVEABLE), SIZE_T(bytes)) else { return false }
      guard let ptr = GlobalLock(hMem) else {
        _ = GlobalFree(hMem)
        return false
      }
      wide.withUnsafeBytes { raw in
        if let src = raw.baseAddress { ptr.copyMemory(from: src, byteCount: bytes) }
      }
      _ = GlobalUnlock(hMem)
      if SetClipboardData(UINT(CF_UNICODETEXT), hMem) != nil {
        return true
      }
      _ = GlobalFree(hMem)
      return false
    }

    package static func clipboardGetFiles() -> [String] {
      guard IsClipboardFormatAvailable(UINT(CF_HDROP)) else { return [] }
      guard openClipboardRetry() else { return [] }
      defer { _ = CloseClipboard() }
      guard let hData = GetClipboardData(UINT(CF_HDROP)) else { return [] }
      let hDrop = hData.assumingMemoryBound(to: HDROP__.self)
      let count = DragQueryFileW(hDrop, 0xFFFFFFFF, nil, 0)
      var result: [String] = []
      result.reserveCapacity(Int(count))
      for i in 0..<count {
        let len = DragQueryFileW(hDrop, i, nil, 0)
        guard len > 0 else { continue }
        var buf = [WCHAR](repeating: 0, count: Int(len) + 1)
        let got = DragQueryFileW(hDrop, i, &buf, len + 1)
        if got > 0 {
          result.append(String(decoding: buf[0..<Int(got)], as: UTF16.self))
        }
      }
      return result
    }

    package static func clipboardAddFiles(_ paths: [String]) -> Bool {
      guard !paths.isEmpty else { return false }
      var multi: [WCHAR] = []
      for raw in paths {
        let norm = normalizeWinPath(raw)
        guard !norm.isEmpty else { continue }
        multi.append(contentsOf: norm.utf16)
        multi.append(0)
      }
      guard !multi.isEmpty else { return false }
      multi.append(0)
      let headerSize = MemoryLayout<DROPFILES>.size
      let payloadBytes = multi.count * MemoryLayout<WCHAR>.size
      guard openClipboardRetry() else { return false }
      defer { _ = CloseClipboard() }
      guard let hMem = GlobalAlloc(UINT(GMEM_MOVEABLE | GMEM_ZEROINIT), SIZE_T(headerSize + payloadBytes))
      else { return false }
      guard let ptr = GlobalLock(hMem) else {
        _ = GlobalFree(hMem)
        return false
      }
      let df = ptr.assumingMemoryBound(to: DROPFILES.self)
      df.pointee.pFiles = DWORD(headerSize)
      df.pointee.fWide = true
      multi.withUnsafeBytes { raw in
        if let src = raw.baseAddress {
          ptr.advanced(by: headerSize).copyMemory(from: src, byteCount: payloadBytes)
        }
      }
      _ = GlobalUnlock(hMem)
      if SetClipboardData(UINT(CF_HDROP), hMem) != nil {
        return true
      }
      _ = GlobalFree(hMem)
      return false
    }

    package static func clipboardAddCustom(format: String, data: Data) -> Bool {
      let fmt = registerClipboardFormat(format)
      guard fmt != 0, openClipboardRetry() else { return false }
      defer { _ = CloseClipboard() }
      let total = MemoryLayout<UInt64>.size + data.count
      guard let hMem = GlobalAlloc(UINT(GMEM_MOVEABLE), SIZE_T(total)) else { return false }
      guard let ptr = GlobalLock(hMem) else {
        _ = GlobalFree(hMem)
        return false
      }
      var len64 = UInt64(data.count)
      withUnsafeBytes(of: &len64) { ptr.copyMemory(from: $0.baseAddress!, byteCount: MemoryLayout<UInt64>.size) }
      if !data.isEmpty {
        data.withUnsafeBytes { raw in
          if let src = raw.baseAddress {
            ptr.advanced(by: MemoryLayout<UInt64>.size).copyMemory(from: src, byteCount: data.count)
          }
        }
      }
      _ = GlobalUnlock(hMem)
      if SetClipboardData(fmt, hMem) != nil { return true }
      _ = GlobalFree(hMem)
      return false
    }

    package static func clipboardGetCustom(format: String) -> Data? {
      let fmt = registerClipboardFormat(format)
      guard fmt != 0, IsClipboardFormatAvailable(fmt), openClipboardRetry() else { return nil }
      defer { _ = CloseClipboard() }
      guard let hData = GetClipboardData(fmt) else { return nil }
      let rawSize = Int(GlobalSize(hData))
      guard rawSize >= MemoryLayout<UInt64>.size, let ptr = GlobalLock(hData) else { return nil }
      defer { _ = GlobalUnlock(hData) }
      var payloadSize: UInt64 = 0
      withUnsafeMutableBytes(of: &payloadSize) { $0.baseAddress!.copyMemory(from: ptr, byteCount: MemoryLayout<UInt64>.size) }
      guard payloadSize <= UInt64(rawSize - MemoryLayout<UInt64>.size) else { return nil }
      let n = Int(payloadSize)
      return n > 0 ? Data(bytes: ptr.advanced(by: MemoryLayout<UInt64>.size), count: n) : Data()
    }

    package static func clipboardGetRTF() -> Data? {
      let fmt = registerClipboardFormat("Rich Text Format")
      guard fmt != 0, IsClipboardFormatAvailable(fmt), openClipboardRetry() else { return nil }
      defer { _ = CloseClipboard() }
      guard let hData = GetClipboardData(fmt) else { return nil }
      let sz = Int(GlobalSize(hData))
      guard sz > 0, let ptr = GlobalLock(hData) else { return nil }
      defer { _ = GlobalUnlock(hData) }
      let bytes = ptr.assumingMemoryBound(to: UInt8.self)
      var actual = 0
      while actual < sz && bytes[actual] != 0 { actual += 1 }
      return actual > 0 ? Data(bytes: ptr, count: actual) : nil
    }

    package static func clipboardGetHTML() -> Data? {
      let fmt = registerClipboardFormat("HTML Format")
      guard fmt != 0, IsClipboardFormatAvailable(fmt), openClipboardRetry() else { return nil }
      defer { _ = CloseClipboard() }
      guard let hData = GetClipboardData(fmt) else { return nil }
      let sz = Int(GlobalSize(hData))
      guard sz > 0, let ptr = GlobalLock(hData) else { return nil }
      defer { _ = GlobalUnlock(hData) }
      let bytes = ptr.assumingMemoryBound(to: UInt8.self)
      var actual = 0
      while actual < sz && bytes[actual] != 0 { actual += 1 }
      guard actual > 0 else { return nil }
      let rawData = Data(bytes: ptr, count: actual)
      if let raw = String(data: rawData, encoding: .utf8),
        let sfRange = raw.range(of: "StartFragment:"),
        let efRange = raw.range(of: "EndFragment:")
      {
        let sStr = raw[sfRange.upperBound...].prefix { $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
        let eStr = raw[efRange.upperBound...].prefix { $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
        if let s = Int(sStr), let e = Int(eStr), s >= 0, e > s, e <= actual {
          return rawData.subdata(in: s..<e)
        }
      }
      return rawData
    }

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

    package static func clipboardGetPNG() -> Data? {
      let pngFmt = registerClipboardFormat("PNG")
      let mimePngFmt = registerClipboardFormat("image/png")
      let hasAny =
        (pngFmt != 0 && IsClipboardFormatAvailable(pngFmt))
        || (mimePngFmt != 0 && IsClipboardFormatAvailable(mimePngFmt))
        || IsClipboardFormatAvailable(UINT(CF_DIBV5))
        || IsClipboardFormatAvailable(UINT(CF_DIB))
        || IsClipboardFormatAvailable(UINT(CF_BITMAP))
      guard hasAny, openClipboardRetry() else { return nil }
      defer { _ = CloseClipboard() }

      for fmt in [pngFmt, mimePngFmt] where fmt != 0 && IsClipboardFormatAvailable(fmt) {
        if let hData = GetClipboardData(fmt) {
          let sz = Int(GlobalSize(hData))
          if sz > 0, let ptr = GlobalLock(hData) {
            let d = Data(bytes: ptr, count: sz)
            _ = GlobalUnlock(hData)
            return d
          }
        }
      }

      if IsClipboardFormatAvailable(UINT(CF_BITMAP)),
        let hData = GetClipboardData(UINT(CF_BITMAP))
      {
        let hBmp = hData.assumingMemoryBound(to: HBITMAP__.self)
        if let png = pngFromHBitmap(hBmp) { return png }
      }

      if IsClipboardFormatAvailable(UINT(CF_DIB)),
        let hDib = GetClipboardData(UINT(CF_DIB)),
        let ptr = GlobalLock(hDib)
      {
        defer { _ = GlobalUnlock(hDib) }
        let bi = ptr.assumingMemoryBound(to: BITMAPINFO.self)
        let hdrSize = Int(bi.pointee.bmiHeader.biSize)
        if hdrSize >= MemoryLayout<BITMAPINFOHEADER>.size, let hdc = GetDC(nil) {
          defer { _ = ReleaseDC(nil, hdc) }
          var paletteBytes = 0
          if bi.pointee.bmiHeader.biCompression == DWORD(BI_BITFIELDS) {
            paletteBytes = hdrSize == MemoryLayout<BITMAPINFOHEADER>.size ? 12 : 0
          } else if bi.pointee.bmiHeader.biBitCount <= 8 {
            let clrUsed = bi.pointee.bmiHeader.biClrUsed
            let colors = clrUsed != 0 ? Int(clrUsed) : (1 << Int(bi.pointee.bmiHeader.biBitCount))
            paletteBytes = colors * MemoryLayout<RGBQUAD>.size
          }
          let bits = ptr.advanced(by: hdrSize + paletteBytes)
          var hdrCopy = bi.pointee.bmiHeader
          if let hBmp = CreateDIBitmap(hdc, &hdrCopy, 0x04 /* CBM_INIT */, bits, bi, UINT(DIB_RGB_COLORS)) {
            defer { _ = DeleteObject(hBmp) }
            if let png = pngFromHBitmap(hBmp) { return png }
          }
        }
      }
      return nil
    }

    package static func clipboardAddPNG(_ data: Data) -> Bool {
      guard !data.isEmpty, openClipboardRetry() else { return false }
      defer { _ = CloseClipboard() }
      var ok = false
      let pngFmt = registerClipboardFormat("PNG")
      if pngFmt != 0, let hPng = GlobalAlloc(UINT(GMEM_MOVEABLE), SIZE_T(data.count)) {
        if let ptr = GlobalLock(hPng) {
          data.withUnsafeBytes { raw in
            if let src = raw.baseAddress { ptr.copyMemory(from: src, byteCount: data.count) }
          }
          _ = GlobalUnlock(hPng)
          if SetClipboardData(pngFmt, hPng) != nil {
            ok = true
          } else {
            _ = GlobalFree(hPng)
          }
        } else {
          _ = GlobalFree(hPng)
        }
      }

      // Also populate CF_DIB (32bpp bottom-up BGRA) for standard Win32 paste targets.
      if let decoded = CrossImageCodec.decodePNG(data) {
        let w = decoded.width
        let h = decoded.height
        let pixelBytes = w * h * 4
        let hdrSize = MemoryLayout<BITMAPINFOHEADER>.size
        if let hDib = GlobalAlloc(UINT(GMEM_MOVEABLE), SIZE_T(hdrSize + pixelBytes)) {
          if let ptr = GlobalLock(hDib) {
            ptr.initializeMemory(as: UInt8.self, repeating: 0, count: hdrSize)
            let hdr = ptr.assumingMemoryBound(to: BITMAPINFOHEADER.self)
            hdr.pointee.biSize = DWORD(hdrSize)
            hdr.pointee.biWidth = LONG(w)
            hdr.pointee.biHeight = LONG(h)  // bottom-up
            hdr.pointee.biPlanes = 1
            hdr.pointee.biBitCount = 32
            hdr.pointee.biCompression = DWORD(BI_RGB)
            hdr.pointee.biSizeImage = DWORD(pixelBytes)
            let dst = ptr.advanced(by: hdrSize).assumingMemoryBound(to: UInt8.self)
            let rgba = decoded.rgba
            for y in 0..<h {
              let srcRow = (h - 1 - y) * w * 4
              let dstRow = y * w * 4
              for x in 0..<w {
                let si = srcRow + x * 4
                let di = dstRow + x * 4
                dst[di] = rgba[si + 2]
                dst[di + 1] = rgba[si + 1]
                dst[di + 2] = rgba[si]
                dst[di + 3] = rgba[si + 3]
              }
            }
            _ = GlobalUnlock(hDib)
            if SetClipboardData(UINT(CF_DIB), hDib) != nil {
              ok = true
            } else {
              _ = GlobalFree(hDib)
            }
          } else {
            _ = GlobalFree(hDib)
          }
        }
      }
      return ok
    }

    // MARK: - File Icons (HICON -> DIB -> Pure-Swift PNG)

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
