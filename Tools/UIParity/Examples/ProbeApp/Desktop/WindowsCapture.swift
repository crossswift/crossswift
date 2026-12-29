import CrossSwiftUIRuntime
import Foundation
import NativeAPI
import WinSDK

extension DesktopShapeProbe {
  static let padding: CGFloat = 12
  @MainActor
  static func configure(_ window: NativeAPI.Window, canvas: CGSize, content: AnyView) -> (CGSize, AnyView) {
    // Leave room for non-client rounding on a borderless HWND.
    let size = CGSize(width: canvas.width + 2 * padding, height: canvas.height + 2 * padding)
    window.setContentSize(.init(width: size.width, height: size.height))
    _ = window.setCornerPreference(.doNotRound)
    window.setNonActivating(true)
    window.center()
    return (size, AnyView(content.padding(padding)))
  }

  static func hostScale(_ window: NativeAPI.Window) throws -> Double {
    guard let raw = window.nativeObject else { throw CaptureError.noWindow }
    return Double(GetDpiForWindow(raw.assumingMemoryBound(to: HWND__.self))) / 96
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

  // Capture our own client surface, without reading any pixels from the desktop.
  static func snapshot(_ window: NativeAPI.Window, canvas: CGSize, name: String) throws {
    guard let raw = window.nativeObject else { throw CaptureError.noWindow }
    let hwnd = raw.assumingMemoryBound(to: HWND__.self)
    var rect = RECT()
    guard GetClientRect(hwnd, &rect) else { throw CaptureError.noContent }
    let scale = try hostScale(window)
    let inset = Int32((padding * scale).rounded())
    let width = rect.right - 2 * inset
    let height = rect.bottom - 2 * inset
    print("\(name) Win32 \(width)×\(height) px at \(scale)×")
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
    // PrintWindow can omit WS_EX_LAYERED child canvases. Reject obscured or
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
    guard let client = GetDC(hwnd) else { throw CaptureError.captureFailed }
    defer { _ = ReleaseDC(hwnd, client) }
    guard BitBlt(dc, 0, 0, width, height, client, inset, inset, DWORD(SRCCOPY | CAPTUREBLT)) else {
      throw CaptureError.captureFailed
    }
    _ = GdiFlush()
    try verifyClient()
    // A top-down BI_RGB bitmap stores opaque BGRX. Do not interpret the X byte as alpha.
    let length = Int(width) * Int(height) * 4
    var bgra = Array(UnsafeRawBufferPointer(start: pixels, count: length))
    for i in stride(from: 3, to: length, by: 4) { bgra[i] = 255 }
    let data = CrossImageCodec.encodePNG(bgra: bgra, width: Int(width), height: Int(height))
    guard !data.isEmpty else { throw CaptureError.encodingFailed }
    try data.write(to: URL(fileURLWithPath: name + ".png"), options: .atomic)
  }
}
