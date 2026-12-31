#if !os(macOS)
  #if os(Windows)
    import WinSDK
  #endif
  import CrossSwiftUIRuntime
  import NativeAPI

  /// Width-aware ellipsis truncation for desktop `NativeAPI.Label`
  /// views on WinUI 3, Win32 GDI, and Linux GTK, where native labels either clip
  /// or force trailing-only ellipsization.
  enum DesktopTextTruncation {
    static let ellipsis = "\u{2026}"

    /// Returns whether `props` is a plain single-line label eligible for desktop
    /// width-aware truncation. Native rich text (`!textRuns.isEmpty`), multi-line
    /// or unbounded labels (`lineLimit != 1`), empty strings, and multi-paragraph
    /// strings containing line breaks remain on their existing native paths.
    static func isEligible(_ props: NativeNodeProps) -> Bool {
      props.lineLimit == 1
        && props.textRuns.isEmpty
        && !props.text.isEmpty
        && !props.text.utf8.contains(10)
        && !props.text.utf8.contains(13)
    }

    /// Returns whether a property mutation mask can change single-line
    /// truncation output (text, truncation mode, line limit, tracking, or font).
    static func propsAffectTruncation(_ changed: NativePropFields) -> Bool {
      !changed.isDisjoint(with: [.text, .font])
    }

    /// Truncates `text` to fit within `maxWidth` according to `mode`, preserving
    /// complete Swift `Character` (extended grapheme cluster) boundaries.
    ///
    /// - Parameters:
    ///   - text: Original logical text.
    ///   - mode: SwiftUI `.head`, `.middle`, or `.tail` truncation mode.
    ///   - maxWidth: Available logical/pixel width for checking whether `text`
    ///     already fits unmodified. Non-positive or non-finite values return `text`.
    ///   - candidateMaxWidth: Optional tighter width budget applied only after
    ///     `text` is confirmed to overflow (e.g., reserving 1px on GTK so
    ///     `PANGO_ELLIPSIZE_END` never appends a second ellipsis to `.head` or
    ///     `.middle` candidates). Defaults to `maxWidth`.
    ///   - measureWidth: Width measurer matching the label's actual rendered
    ///     font, tracking, and DPI scale.
    static func truncate(
      _ text: String,
      mode: CrossSwiftUIRuntime.Text.TruncationMode,
      maxWidth: Double,
      candidateMaxWidth: Double? = nil,
      measureWidth: (String) -> Double
    ) -> String {
      guard !text.isEmpty, maxWidth.isFinite, maxWidth > 0 else {
        return text
      }
      let fullWidth = measureWidth(text)
      guard fullWidth.isFinite, fullWidth > maxWidth else {
        return text
      }

      let budget = min(maxWidth, max(0, candidateMaxWidth ?? maxWidth))
      let ellipsisWidth = measureWidth(ellipsis)
      if !ellipsisWidth.isFinite || ellipsisWidth > budget {
        return ellipsis
      }

      let characters = Array(text)
      guard characters.count > 1 else {
        return ellipsis
      }

      switch mode {
      case .tail:
        return fittingTail(characters) { candidate in
          let width = measureWidth(candidate)
          return width.isFinite && width <= budget
        } ?? text
      case .head:
        return truncateHead(characters, budget: budget, measureWidth: measureWidth)
      case .middle:
        return truncateMiddle(
          characters,
          budget: budget,
          ellipsisWidth: ellipsisWidth,
          measureWidth: measureWidth
        )
      }
    }

    private static func isTrimmableSpace(_ ch: Character) -> Bool {
      ch == " " || ch == "\t"
    }

    private static func trimmedPrefixCount(_ chars: [Character], count: Int) -> Int {
      var end = count
      while end > 0 && isTrimmableSpace(chars[end - 1]) {
        end -= 1
      }
      return end
    }

    private static func trimmedSuffixStart(_ chars: [Character], start: Int) -> Int {
      var idx = start
      while idx < chars.count && isTrimmableSpace(chars[idx]) {
        idx += 1
      }
      return idx
    }

    /// Returns the full logical text for `props` (for accessibility and
    /// comparison against clipped display content), deriving it from `textRuns`
    /// when `props.text` is empty.
    static func logicalText(for props: NativeNodeProps) -> String {
      if !props.text.isEmpty || props.textRuns.isEmpty {
        return props.text
      }
      return props.textRuns.map(\.text).joined()
    }

    /// Hard breaks delimit paragraphs. A blank last paragraph stays blank.
    static func paragraphTail(_ text: String, limit: Int) -> String? {
      guard limit > 1 else { return nil }
      var lines = 1
      for index in text.indices where text[index].isNewline {
        if lines == limit {
          let prefix = text[..<index]
          return String(prefix) + (prefix.last?.isNewline == true || prefix.last == "…" ? "" : ellipsis)
        }
        lines += 1
      }
      return nil
    }

    /// Slice at the byte boundary determined on the *joined* grapheme stream.
    /// A combining character or a ZWJ sequence may span several styling runs.
    static func displayedRuns<Run>(
      _ runs: [Run], display: String, text: WritableKeyPath<Run, String>
    ) -> [Run] {
      guard !runs.isEmpty else { return [] }
      let suffix = display.hasSuffix(ellipsis) ? ellipsis : ""
      var remaining = display.utf8.count - suffix.utf8.count
      var result: [Run] = []
      for var run in runs {
        let value = run[keyPath: text]
        guard !value.isEmpty else { continue }
        if remaining <= value.utf8.count {
          run[keyPath: text] = String(decoding: value.utf8.prefix(remaining), as: UTF8.self) + suffix
          result.append(run)
          break
        }
        remaining -= value.utf8.count
        result.append(run)
      }
      return result
    }

    /// An unavailable measurement must leave native truncation in charge.
    /// Never trim an exact fit, even if appending the ellipsis would overflow.
    static func multilineTail(
      _ text: String, limit: Int, lineCount: (String) -> Int?
    ) -> String {
      guard limit > 1, !text.isEmpty else { return text }
      // Probe only as far as necessary. A long label in a narrow frame
      // should not have to shape its entire hidden suffix on each resize.
      var length = 64
      while true {
        let prefix = text.prefix(length)
        guard let count = lineCount(String(prefix)), count > 0 else { return text }
        if count > limit {
          return fittingTail(Array(prefix), normalizeTail: true) { candidate in
            guard let lines = lineCount(candidate), lines > 0 else { return nil }
            return lines <= limit
          } ?? text
        }
        guard prefix.endIndex != text.endIndex, length <= Int.max / 2 else { return text }
        length *= 2
      }
    }

    /// Trim only horizontal Unicode whitespace (ASCII
    /// space, tab, NBSP, ideographic space, etc.). Preserves a whitespace base
    /// carrying visible combining marks (e.g. `" \u{0301}"`).
    private static func isTrimmableWhitespace(_ ch: Character) -> Bool {
      !ch.isNewline && !ch.unicodeScalars.isEmpty && ch.unicodeScalars.allSatisfy { $0.properties.isWhitespace }
    }

    private static func fittingTail(
      _ chars: [Character], normalizeTail: Bool = false, fits: (String) -> Bool?
    ) -> String? {
      func candidate(_ count: Int) -> String {
        var end = count
        if normalizeTail {
          while end > 0 && (isTrimmableWhitespace(chars[end - 1]) || chars[end - 1] == "…") {
            end -= 1
          }
        } else {
          end = trimmedPrefixCount(chars, count: count)
        }
        return String(chars[..<end]) + ellipsis
      }
      var lo = 0
      var hi = chars.count - 1
      while lo < hi {
        let mid = lo + (hi - lo + 1) / 2
        guard let fitsCandidate = fits(candidate(mid)) else { return nil }
        if fitsCandidate {
          lo = mid
        } else {
          hi = mid - 1
        }
      }
      return candidate(lo)
    }

    private static func truncateHead(
      _ chars: [Character],
      budget: Double,
      measureWidth: (String) -> Double
    ) -> String {
      let count = chars.count
      var lo = 0
      var hi = count - 1
      while lo < hi {
        let mid = lo + (hi - lo + 1) / 2
        let start = trimmedSuffixStart(chars, start: count - mid)
        let candidate = start < count ? ellipsis + String(chars[start..<count]) : ellipsis
        let width = measureWidth(candidate)
        if width.isFinite && width <= budget {
          lo = mid
        } else {
          hi = mid - 1
        }
      }
      let finalStart = trimmedSuffixStart(chars, start: count - lo)
      return finalStart < count ? ellipsis + String(chars[finalStart..<count]) : ellipsis
    }

    private static func truncateMiddle(
      _ chars: [Character],
      budget: Double,
      ellipsisWidth: Double,
      measureWidth: (String) -> Double
    ) -> String {
      let count = chars.count
      let prefixTarget = (budget + ellipsisWidth) * 0.5

      var headLo = 0
      var headHi = count - 1
      while headLo < headHi {
        let mid = headLo + (headHi - headLo + 1) / 2
        let end = trimmedPrefixCount(chars, count: mid)
        let candidate = end > 0 ? String(chars[0..<end]) + ellipsis : ellipsis
        let width = measureWidth(candidate)
        if width.isFinite && width <= prefixTarget {
          headLo = mid
        } else {
          headHi = mid - 1
        }
      }

      var headEnd = trimmedPrefixCount(chars, count: headLo)
      let prefixStr = headEnd > 0 ? String(chars[0..<headEnd]) : ""

      var tailLo = 0
      var tailHi = max(0, count - 1 - headLo)
      while tailLo < tailHi {
        let mid = tailLo + (tailHi - tailLo + 1) / 2
        let start = trimmedSuffixStart(chars, start: count - mid)
        let candidate = start < count
          ? prefixStr + ellipsis + String(chars[start..<count])
          : prefixStr + ellipsis
        let width = measureWidth(candidate)
        if width.isFinite && width <= budget {
          tailLo = mid
        } else {
          tailHi = mid - 1
        }
      }

      let tailStart = trimmedSuffixStart(chars, start: count - tailLo)
      let suffixStr = tailStart < count ? String(chars[tailStart..<count]) : ""

      // Claim any remaining space on the prefix side when the next suffix
      // character was too wide, always omitting at least one character.
      while headLo + 1 + tailLo < count {
        let nextEnd = trimmedPrefixCount(chars, count: headLo + 1)
        if nextEnd == headEnd {
          headLo += 1
          continue
        }
        let candidate = String(chars[0..<nextEnd]) + ellipsis + suffixStr
        let width = measureWidth(candidate)
        if width.isFinite && width <= budget {
          headLo += 1
          headEnd = nextEnd
        } else {
          break
        }
      }

      let finalPrefix = headEnd > 0 ? String(chars[0..<headEnd]) : ""
      return finalPrefix + ellipsis + suffixStr
    }

    /// WinUI measures a detached TextBlock as ceil(width + 0.5). Remove
    /// its typical one-DIP cushion for the fit check. Once text overflows,
    /// keep that space for head/middle to avoid a second, trailing ellipsis.
    static func truncateWinUI(
      text: String,
      mode: CrossSwiftUIRuntime.Text.TruncationMode,
      font: Font,
      tracking: Double,
      availableWidth: Double,
      measureNativeWidth: ((String) -> Double)? = nil
    ) -> String {
      truncateWithNativeMeasure(
        text: text, mode: mode, font: font, tracking: tracking,
        availableWidth: availableWidth, cushion: 1,
        candidateMaxWidth: mode == .tail ? nil : availableWidth - 1,
        measureNativeWidth: measureNativeWidth
      )
    }

    private static func truncateWithNativeMeasure(
      text: String,
      mode: CrossSwiftUIRuntime.Text.TruncationMode,
      font: Font,
      fontSizeOverride: Double? = nil,
      tracking: Double,
      availableWidth: Double,
      cushion: Double,
      candidateMaxWidth: Double? = nil,
      measureNativeWidth: ((String) -> Double)? = nil
    ) -> String {
      let family: String? = font.family.isEmpty ? nil : font.family
      let resolvedSize = fontSizeOverride ?? Double(font.size)
      let options = NativeAPI.TextMeasureOptions(
        fontFamily: family,
        fontSize: resolvedSize,
        fontWeight: CInt(font.weight.value.rounded()),
        italic: font.isItalic,
        maxWidth: 0.0,
        lineLimit: 1,
        lineSpacing: 0.0,
        tracking: tracking, truncationMode: .tail
      )
      return truncate(
        text,
        mode: mode,
        maxWidth: availableWidth,
        candidateMaxWidth: candidateMaxWidth,
        measureWidth: { candidate in
          guard !candidate.isEmpty else { return 0 }
          let measured =
            measureNativeWidth?(candidate)
            ?? NativeAPI.View.measureText(candidate, options: options).width
          guard measured.isFinite, measured > 0 else { return 0 }
          return max(0.0, measured - cushion)
        }
      )
    }

    #if os(Windows)
      private static let systemMessageLogFont: LOGFONTW = {
        var ncm = NONCLIENTMETRICSW()
        ncm.cbSize = UINT(MemoryLayout<NONCLIENTMETRICSW>.size)
        if SystemParametersInfoW(
          UINT(SPI_GETNONCLIENTMETRICS),
          ncm.cbSize,
          &ncm,
          0
        ) != false {
          return ncm.lfMessageFont
        }
        var lf = LOGFONTW()
        if let stock = GetStockObject(DEFAULT_GUI_FONT) {
          _ = GetObjectW(stock, Int32(MemoryLayout<LOGFONTW>.size), &lf)
        }
        return lf
      }()

      private static func buildGDILogFont(
        font: Font,
        scale: Double,
        italic: Bool,
        underline: Bool,
        strikethrough: Bool
      ) -> LOGFONTW {
        var lf = systemMessageLogFont
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1.0
        let size = Double(font.size)
        if size.isFinite, size > 0 {
          lf.lfHeight = -LONG(max(1.0, (size * safeScale).rounded()))
        }
        let weight = Int(font.weight.value.rounded())
        if weight > 0 {
          lf.lfWeight = LONG(min(900, max(100, weight)))
        }
        lf.lfItalic = italic ? 1 : 0
        lf.lfUnderline = underline ? 1 : 0
        lf.lfStrikeOut = strikethrough ? 1 : 0
        if !font.family.isEmpty && font.family != "system-ui" {
          let face: String
          if font.family == "monospace" || font.family == "ui-monospace" {
            face = "Consolas"
          } else if font.family == "serif" || font.family == "ui-serif" {
            face = "Georgia"
          } else if font.family == "sans-serif" {
            face = "Segoe UI"
          } else {
            face = font.family
          }
          let utf16 = Array(face.utf16)
          withUnsafeMutablePointer(to: &lf.lfFaceName) { ptr in
            ptr.withMemoryRebound(to: WCHAR.self, capacity: Int(LF_FACESIZE)) { dst in
              let maxChars = max(0, Int(LF_FACESIZE) - 1)
              let count = min(utf16.count, maxChars)
              for i in 0..<count {
                dst[i] = utf16[i]
              }
              dst[count] = 0
            }
          }
        }
        return lf
      }

      /// Truncates a Win32 GDI single-line label using the exact GDI `HFONT`,
      /// `SetTextCharacterExtra`, and physical pixel width (`ToPixels(width, scale)`)
      /// used by `LabelPaintSubclassProc`.
      static func truncateWin32GDI(
        text: String,
        mode: CrossSwiftUIRuntime.Text.TruncationMode,
        font: Font,
        tracking: Double,
        underline: Bool,
        strikethrough: Bool,
        usesSyntheticRun: Bool,
        lineSpacing: Double,
        availableWidth: Double,
        scale: Double
      ) -> String {
        guard !text.isEmpty, availableWidth.isFinite, availableWidth > 0 else {
          return text
        }
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1.0
        let maxWidthPx = Double(max(0, Int((availableWidth * safeScale).rounded())))
        guard maxWidthPx > 0 else { return text }

        if let hdc = CreateCompatibleDC(nil) {
          defer { _ = DeleteDC(hdc) }
          var lf = buildGDILogFont(
            font: font,
            scale: safeScale,
            italic: usesSyntheticRun && font.isItalic,
            underline: usesSyntheticRun && underline,
            strikethrough: usesSyntheticRun && strikethrough
          )
          if let hfont = CreateFontIndirectW(&lf) {
            let fontObject = UnsafeMutableRawPointer(hfont)
            defer { _ = DeleteObject(fontObject) }
            let previousFont = SelectObject(hdc, fontObject)
            defer {
              if let previousFont {
                _ = SelectObject(hdc, previousFont)
              }
            }
            let extraPx = tracking != 0 ? Int32((tracking * safeScale).rounded()) : 0
            let previousExtra = GetTextCharacterExtra(hdc)
            if extraPx != 0 {
              _ = SetTextCharacterExtra(hdc, extraPx)
            }
            defer {
              if extraPx != 0 {
                _ = SetTextCharacterExtra(hdc, previousExtra)
              }
            }
            let useExtentOnly = usesSyntheticRun || lineSpacing != 0
            let calcFlags: UINT =
              UINT(DT_CALCRECT) | UINT(DT_SINGLELINE) | UINT(DT_NOPREFIX) | UINT(DT_EXPANDTABS)
            return truncate(
              text,
              mode: mode,
              maxWidth: maxWidthPx,
              measureWidth: { candidate in
                guard !candidate.isEmpty else { return 0 }
                let utf16 = Array(candidate.utf16) + [0]
                let len = Int32(utf16.count - 1)
                guard len > 0 else { return 0 }
                return utf16.withUnsafeBufferPointer { buf in
                  guard let base = buf.baseAddress else { return 0 }
                  if useExtentOnly {
                    var sz = SIZE()
                    guard GetTextExtentPoint32W(hdc, base, len, &sz) != false else { return 0 }
                    return max(0, Double(sz.cx))
                  }
                  var rc = RECT()
                  _ = DrawTextW(hdc, base, len, &rc, calcFlags)
                  var widthPx = max(0, Double(rc.right - rc.left))
                  if extraPx > 0 {
                    var sz = SIZE()
                    if GetTextExtentPoint32W(hdc, base, len, &sz) != false {
                      widthPx = max(widthPx, Double(sz.cx))
                    }
                  }
                  return widthPx
                }
              }
            )
          }
        }

        return truncateWithNativeMeasure(
          text: text,
          mode: mode,
          font: font,
          tracking: tracking,
          availableWidth: availableWidth,
          cushion: 2.0
        )
      }
    #endif

    #if os(Linux) && !CROSS_SWIFTUI_HARMONY
      /// Truncates a Linux GTK single-line label using `NativeAPI.View.measureText`
      /// (GTK's `PangoContext`), stripping its 3pt layout clipping cushion and
      /// matching `ApplyCssNow`'s `%.2fpx` font-size formatting.
      static func truncateLinuxGTK(
        text: String,
        mode: CrossSwiftUIRuntime.Text.TruncationMode,
        font: Font,
        tracking: Double,
        availableWidth: Double
      ) -> String {
        guard !text.isEmpty, availableWidth.isFinite, availableWidth > 0 else {
          return text
        }
        let allocatedWidth = Double(max(0, Int(availableWidth.rounded())))
        guard allocatedWidth > 0 else { return text }
        let roundedSize = (Double(font.size) * 100.0).rounded() / 100.0
        let fontSizeOverride = roundedSize > 0 ? roundedSize : Double(font.size)
        // Reserve 1px when truncating `.head` or `.middle` so GTK's fixed
        // `PANGO_ELLIPSIZE_END` never appends a second trailing ellipsis.
        let candidateBudget = mode == .tail ? allocatedWidth : max(0.0, allocatedWidth - 1.0)
        return truncateWithNativeMeasure(
          text: text,
          mode: mode,
          font: font,
          fontSizeOverride: fontSizeOverride,
          tracking: tracking,
          availableWidth: allocatedWidth,
          cushion: 3.0,
          candidateMaxWidth: candidateBudget
        )
      }
    #endif
  }
#endif
