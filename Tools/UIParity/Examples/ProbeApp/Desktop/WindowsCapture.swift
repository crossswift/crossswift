import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import WinSDK

extension DesktopShapeProbe {
  static func acceptsDirectSnapshot(at path: String) throws -> Bool {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard let frame = CrossImageCodec.decodePNG(data) else { throw CaptureError.encodingFailed }
    return frame.rgba.withUnsafeBytes { bytes in
      let words = bytes.bindMemory(to: UInt32.self)
      return words.contains { $0 != words[0] }
    }
  }

  static let padding: CGFloat = 12
  @MainActor
  static func configure(
    _ window: NativeAPI.Window,
    canvas: CGSize,
    content: AnyView,
    allowsActivation: Bool = false
  ) -> (CGSize, AnyView) {
    // Leave room for non-client rounding on a borderless HWND.
    let size = CGSize(width: canvas.width + 2 * padding, height: canvas.height + 2 * padding)
    window.setContentSize(.init(width: size.width, height: size.height))
    _ = window.setCornerPreference(.doNotRound)
    window.setNonActivating(!allowsActivation)
    window.center()
    return (size, AnyView(content.padding(padding)))
  }

  @MainActor
  static func activateWindow(_ window: NativeAPI.Window) {
    window.setNonActivating(false)
    if window.isMinimized { window.restore() }
    window.show()
    window.focus()
  }

  @MainActor
  static func deactivateWindow(_ window: NativeAPI.Window) {
    window.blur()
  }

  static func pump(milliseconds: Int) {
    let until = GetTickCount64() + UInt64(milliseconds)
    var message = MSG()
    while GetTickCount64() < until {
      if PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) {
        _ = TranslateMessage(&message)
        _ = DispatchMessageW(&message)
      } else {
        Sleep(1)
      }
    }
  }

  // Read only the verified, visible client rectangle from the composited desktop.
  static func platformSnapshot(_ window: NativeAPI.Window, canvas: CGSize, name: String) throws {
    guard let raw = window.nativeObject else { throw CaptureError.noWindow }
    let hwnd = raw.assumingMemoryBound(to: HWND__.self)
    var rect = RECT()
    guard GetClientRect(hwnd, &rect) else { throw CaptureError.noContent }
    let scale = try hostScale(window)
    let inset = Int32((padding * scale).rounded())
    let width = rect.right - 2 * inset
    let height = rect.bottom - 2 * inset
    print("\(name) GDI screen fallback \(width)×\(height) px at \(scale)×")
    guard width == Int32((canvas.width * scale).rounded()),
      height == Int32((canvas.height * scale).rounded())
    else { throw CaptureError.wrongSize }
    guard let dc = CreateCompatibleDC(nil) else { throw CaptureError.captureFailed }
    defer { _ = DeleteDC(dc) }
    var info = BITMAPINFO()
    info.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
    info.bmiHeader.biWidth = width
    info.bmiHeader.biHeight = -height
    info.bmiHeader.biPlanes = 1
    info.bmiHeader.biBitCount = 32
    info.bmiHeader.biCompression = DWORD(BI_RGB)
    var bits: UnsafeMutableRawPointer?
    guard let bitmap = CreateDIBSection(dc, &info, UINT(DIB_RGB_COLORS), &bits, nil, 0),
      let pixels = bits
    else { throw CaptureError.captureFailed }
    defer { _ = DeleteObject(bitmap) }
    let previous = SelectObject(dc, bitmap)
    defer { _ = SelectObject(dc, previous) }
    // A WinUI island can be black in GetDC(hwnd). Reject obscured or
    // partly off-screen clients and include the composited child windows.
    func verifyClient() throws {
      var outside: [String] = []
      for y in [0, height / 2, height - 1] {
        for x in [0, width / 2, width - 1] {
          var point = POINT(x: x + inset, y: y + inset)
          guard ClientToScreen(hwnd, &point) else { throw CaptureError.noContent }
          if GetAncestor(WindowFromPoint(point), UINT(GA_ROOT)) != hwnd {
            outside.append("(\(point.x), \(point.y))")
          }
        }
      }
      if !outside.isEmpty {
        throw CaptureError.obscured(outside)
      }
    }
    try verifyClient()
    var origin = POINT(x: inset, y: inset)
    guard ClientToScreen(hwnd, &origin) else { throw CaptureError.noContent }
    guard let client = GetDC(nil) else { throw CaptureError.captureFailed }
    defer { _ = ReleaseDC(nil, client) }
    guard BitBlt(dc, 0, 0, width, height, client, origin.x, origin.y, DWORD(SRCCOPY | CAPTUREBLT)) else {
      throw CaptureError.captureFailed
    }
    _ = GdiFlush()
    try verifyClient()
    // A top-down BI_RGB bitmap stores opaque BGRX. Do not interpret the X byte as alpha.
    let length = Int(width) * Int(height) * 4
    var bgra = Array(UnsafeRawBufferPointer(start: pixels, count: length))
    // Reject black frames even when their three hashes match.
    var hasColor = false
    for i in stride(from: 0, to: length, by: 4) {
      hasColor = hasColor || bgra[i] != 0 || bgra[i + 1] != 0 || bgra[i + 2] != 0
      bgra[i + 3] = 255
    }
    guard hasColor else { throw CaptureError.captureFailed }
    let data = CrossImageCodec.encodePNG(bgra: bgra, width: Int(width), height: Int(height))
    guard !data.isEmpty else { throw CaptureError.encodingFailed }
    try data.write(to: URL(fileURLWithPath: name + ".png"), options: .atomic)
  }
}
