private let _sfSymbolCircle = "M12 2a10 10 0 1 0 0 20 10 10 0 1 0 0-20Z"
private let _sfSymbolDocBase = "M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8Zm0 0v6h6"
private let _sfSymbolWinBase = "M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Zm0 4h18"
private let _sfSymbolCloudBase = "M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z"

private func _expandSFSymbolSpec(_ spec: UnsafeBufferPointer<UInt8>) -> [String] {
  let raw = String(decoding: spec, as: UTF8.self)
  var paths: [String] = []
  for seg in raw.split(separator: "|") {
    switch seg {
    case "$C": paths.append(_sfSymbolCircle)
    case "$D": paths.append(_sfSymbolDocBase)
    case "$W": paths.append(_sfSymbolWinBase)
    case "$L": paths.append(_sfSymbolCloudBase)
    default: paths.append(String(seg))
    }
  }
  return paths
}

/// Scans a static `name\tspec\n` UTF-8 symbol table for `name` without allocating
/// entries for unrelated symbols.
private func _lookupInSFSymbolTable(
  _ nameUTF8: [UInt8],
  in table: StaticString
) -> [String]? {
  let nameCount = nameUTF8.count
  guard nameCount > 0 else { return nil }
  return table.withUTF8Buffer { buf in
    let count = buf.count
    var lineStart = 0
    while lineStart < count {
      var lineEnd = lineStart
      while lineEnd < count && buf[lineEnd] != 0x0A {
        lineEnd += 1
      }
      if lineStart + nameCount < lineEnd && buf[lineStart + nameCount] == 0x09 {
        var matched = true
        for k in 0..<nameCount where buf[lineStart + k] != nameUTF8[k] {
          matched = false
          break
        }
        if matched {
          let specStart = lineStart + nameCount + 1
          let specLen = lineEnd - specStart
          if specLen > 0, let base = buf.baseAddress {
            return _expandSFSymbolSpec(UnsafeBufferPointer(start: base + specStart, count: specLen))
          }
          return []
        }
      }
      lineStart = lineEnd + 1
    }
    return nil
  }
}

/// Lazily looks up a single built-in SF Symbol definition on demand.
/// Checks filled definitions first so duplicates preserve the original table precedence.
internal func lookupBuiltinSFSymbol(
  _ name: String
) -> (viewBox: CGRect, strokeWidth: Double, paths: [String])? {
  #if os(Android) || (CROSS_SWIFTUI_HARMONY && !CROSS_SWIFTUI_HARMONY_DESKTOP)
  // Framework7 outlines are also filled compound paths, on a 56-unit canvas.
  if let path = framework7IconPath(name) {
    return (CGRect(x: 0, y: 0, width: 56, height: 56), 0, [path])
  }
  #endif
  let nameUTF8 = Array(name.utf8)
  let box = CGRect(x: 0, y: 0, width: 24, height: 24)
  if let paths = _lookupInSFSymbolTable(nameUTF8, in: _filledSFSymbolTable) {
    return (box, 0, paths)
  }
  if let paths = _lookupInSFSymbolTable(nameUTF8, in: _outlineSFSymbolTable) {
    return (box, 2.0, paths)
  }
  return nil
}

private let _outlineSFSymbolTable: StaticString = """
circle	$C
accessibility	$C|M12 7v1m-4 2h8m-4 0v4m-2 4 2-4 2 4
antenna.radiowaves.left.and.right	M12 12v8|M12 12a1 1 0 1 0 0-2 1 1 0 0 0 0 2Z|M8.5 8.5a5 5 0 0 0 0 7|M15.5 8.5a5 5 0 0 1 0 7|M5.5 5.5a9 9 0 0 0 0 13|M18.5 5.5a9 9 0 0 1 0 13
antenna.radiowaves.left.and.right.slash	M12 12v8|M8.5 8.5a5 5 0 0 0 0 7|M15.5 8.5a5 5 0 0 1 0 7|M3 3l18 18
apple.intelligence	M12 3l2.2 5.8L20 11l-5.8 2.2L12 19l-2.2-5.8L4 11l5.8-2.2Z|M19 3v4m-2-2h4
arrow.clockwise	M21 12a9 9 0 1 1-2.64-6.36L21 8|M21 3v5h-5
arrow.counterclockwise	M3 12a9 9 0 1 0 2.64-6.36L3 8|M3 3v5h5
arrow.down	M12 5v14|M19 12l-7 7-7-7
arrow.down.circle	$C|M12 8v8|M8 12l4 4 4-4
arrow.down.circle.fill	$C|M12 8v8|M8 12l4 4 4-4
arrow.down.doc	$D|M12 11v6|M9.5 14.5 12 17l2.5-2.5
arrow.right	M5 12h14|M12 5l7 7-7 7
arrow.turn.down.right	M6 4v9a3 3 0 0 0 3 3h10|M15 12l4 4-4 4
arrow.up	M12 19V5|M5 12l7-7 7 7
arrow.up.forward.app	M21 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h6|M21 3l-9 9|M15 3h6v6
arrow.up.right	M7 17L17 7|M7 7h10v10
arrow.uturn.backward	M9 14 4 9l5-5|M4 9h10.5a5.5 5.5 0 0 1 0 11H11
bold	M6 4h8a4 4 0 0 1 4 4 4 4 0 0 1-4 4H6Z|M6 12h9a4 4 0 0 1 4 4 4 4 0 0 1-4 4H6Z
book	M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z
brain	M12 5a3 3 0 1 0-5.997.125 4 4 0 0 0-2.526 5.77 4 4 0 0 0 .556 6.588A4 4 0 1 0 12 18Z|M12 5a3 3 0 1 1 5.997.125 4 4 0 0 1 2.526 5.77 4 4 0 0 1-.556 6.588A4 4 0 1 1 12 18Z
bubble.left.and.bubble.right	M14 9a2 2 0 0 1-2 2H6l-4 4V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2Z|M18 9h2a2 2 0 0 1 2 2v11l-4-4h-6a2 2 0 0 1-2-2v-1
bubble.left.fill	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z
calendar	M3 6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M16 2v4M8 2v4M3 10h18
calendar.badge.exclamationmark	M21 10V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h8|M16 2v4M8 2v4M3 10h18|M19 15v3m0 3h.01
calendar.day.timeline.left	M3 6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8 2v4m8-4v4M3 10h18M8 14h8M8 18h5
character.cursor.ibeam	M16 4h4m-2 0v16m-2 0h4|M5 18l3.5-10L12 18m-5.5-3h4
chart.line.uptrend.xyaxis	M3 3v18h18|M19 9l-5 5-4-4-3 3|M15 9h4v4
checklist	M3.5 5.5 5 7l2.5-2.5|M3.5 11.5 5 13l2.5-2.5|M3.5 17.5 5 19l2.5-2.5|M11 6h9M11 12h9M11 18h9
checkmark	M20 6 9 17l-5-5
checkmark.circle	$C|M9 12l2 2 4-4
checkmark.circle.fill	$C|M9 12l2 2 4-4
checkmark.icloud.fill	$L|M9.5 14l2 2 3.5-3.5
chevron.backward	M15 18l-6-6 6-6
chevron.down	M6 9l6 6 6-6
chevron.forward	M9 18l6-6-6-6
chevron.left	M15 18l-6-6 6-6
chevron.left.forwardslash.chevron.right	M16 18l6-6-6-6|M8 6l-6 6 6 6|M14.5 4l-5 16
chevron.right	M9 18l6-6-6-6
chevron.up	M18 15l-6-6-6 6
clock	$C|M12 6v6l4 2
clock.arrow.circlepath	M3 12a9 9 0 1 0 3-6.7L3 8|M3 3v5h5|M12 7v5l3 2
clock.arrow.trianglehead.2.counterclockwise.rotate.90	M3 12a9 9 0 1 0 3-6.7L3 8|M3 3v5h5|M12 7v5l3 2
command	M18 3a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3 3 3 0 0 0 3-3 3 3 0 0 0-3-3H6a3 3 0 0 0-3 3 3 3 0 0 0 3 3 3 3 0 0 0 3-3V6a3 3 0 0 0-3-3 3 3 0 0 0-3 3 3 3 0 0 0 3 3h12a3 3 0 0 0 3-3 3 3 0 0 0-3-3Z
curlybraces	M8 3H7a2 2 0 0 0-2 2v5a2 2 0 0 1-2 2 2 2 0 0 1 2 2v5c0 1.1.9 2 2 2h1|M16 21h1a2 2 0 0 0 2-2v-5c0-1.1.9-2 2-2a2 2 0 0 1-2-2V5a2 2 0 0 0-2-2h-1
doc	$D
doc.badge.exclamationmark	$D|M12 11v4m0 3h.01
doc.badge.gearshape	$D|M12 15a2 2 0 1 0 0-4 2 2 0 0 0 0 4Z
doc.on.clipboard	M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2|M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1Z
doc.on.doc	M8 8V4a2 2 0 0 1 2-2h8l4 4v10a2 2 0 0 1-2 2h-4|M4 10a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z
doc.on.doc.fill	M8 8V4a2 2 0 0 1 2-2h8l4 4v10a2 2 0 0 1-2 2h-4|M4 10a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z
dot.radiowaves.left.and.right	M12 10.5a1.5 1.5 0 1 0 0 3 1.5 1.5 0 1 0 0-3Z|M8.5 8.5a5 5 0 0 0 0 7|M15.5 8.5a5 5 0 0 1 0 7|M5.5 5.5a9.2 9.2 0 0 0 0 13|M18.5 5.5a9.2 9.2 0 0 1 0 13
doc.text	$D|M8 13h8M8 17h8M8 9h2
doc.text.viewfinder	M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2|M8 9h8M8 13h8M8 17h5
door.left.hand.open	M13 4h3a2 2 0 0 1 2 2v14|M2 20h3|M13 20h9|M10 12v.01|M13 4.562v16.157a1 1 0 0 1-1.242.97L5 20V5.562a2 2 0 0 1 1.515-1.94l4-1A2 2 0 0 1 13 4.561Z
exclamationmark	M12 5v9|M12 19h.01
exclamationmark.icloud	$L|M12 11v4m0 3h.01
exclamationmark.icloud.fill	$L|M12 11v4m0 3h.01
exclamationmark.triangle	M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z|M12 9v4m0 4h.01
exclamationmark.triangle.fill	M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z|M12 9v4m0 4h.01
externaldrive	M22 12H2|M5.45 5.11 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11Z|M6 16h.01M10 16h.01
eye	M2 12s3-7 10-7 10 7 10 7-3 7-10 7-10-7-10-7Z|M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z
eye.slash	M9.88 9.88a3 3 0 1 0 4.24 4.24|M10.73 5.08A10.43 10.43 0 0 1 12 5c7 0 10 7 10 7a13.16 13.16 0 0 1-1.67 2.68|M6.61 6.61A13.526 13.526 0 0 0 2 12s3 7 10 7a9.74 9.74 0 0 0 5.39-1.61|M2 2l20 20
face.smiling	$C|M8 14s1.5 2 4 2 4-2 4-2|M9 9h.01M15 9h.01
folder	M4 20h16a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.93a2 2 0 0 1-1.66-.9l-.82-1.2A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13c0 1.1.9 2 2 2Z
gearshape	M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z
globe	$C|M2 12h20|M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10Z
hammer	M15 12l-8.5 8.5c-.83.83-2.17.83-3 0a2.12 2.12 0 0 1 0-3L12 9|M17.64 15 22 10.64|M20.91 11.7l-1.25-1.25c-.6-.6-.93-1.4-.93-2.25v-.86L16.01 4.6a5.56 5.56 0 0 0-3.94-1.64H9l.92.82A6.18 6.18 0 0 1 12 8.4v1.56l2 2h2.47l2.26 1.91
heart	M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z
icloud.slash	$L|M2 2l20 20
info.circle	$C|M12 16v-4m0-4h.01
internaldrive	M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M2 14h20|M6 17h.01
internaldrive.fill	M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M2 14h20|M6 17h.01
italic	M19 4h-9M14 20H5M15 4 9 20
key	M21 2l-2 2m-7.61 7.61a5.5 5.5 0 1 1-7.778 7.778 5.5 5.5 0 0 1 7.777-7.777Zm0 0L15.5 7.5m0 0 3 3L22 7l-3-3m-3.5 3.5L19 4
keyboard	M2 6a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2Z|M6 8h.01M10 8h.01M14 8h.01M18 8h.01M6 12h.01M10 12h.01M14 12h.01M18 12h.01M8 16h8
link	M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71|M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71
list.bullet	M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01
list.bullet.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M7 8h.01M11 8h6M7 12h.01M11 12h6M7 16h.01M11 16h6
list.dash.header.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M7 7.5h10|M7 12h2M11 12h6M7 16h2M11 16h6
number.sign	M4 9h16M4 15h16M10 3 8 21M16 3l-2 18
pizza.slice	M12 2 3 20c5 2 13 2 18 0Z|M9.5 13h.01M14 11h.01M12.5 16h.01
square.grid.3x3.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8 8h.01M12 8h.01M16 8h.01M8 12h.01M12 12h.01M16 12h.01M8 16h.01M12 16h.01M16 16h.01
text.book.closed	M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z|M9 7h7M9 11h5
questionmark.square.dashed	M5 3h4M15 3h4M5 21h4M15 21h4M3 5v4M3 15v4M21 5v4M21 15v4|M9.5 9.5a2.5 2.5 0 0 1 4.5 1.5c0 1.5-2 2-2 3.5|M12 17.5h.01
list.number	M10 6h11M10 12h11M10 18h11M4 6h1v4M4 10h2M6 18H4c0-1 2-2 2-3s-1-1.5-2-1
lock.fill	M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2Z|M7 11V7a5 5 0 0 1 10 0v4
lock.shield	M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10Z|M12 11v3
macwindow	$W
macwindow.and.cursorarrow	$W|M13 13l6 2-2.5 1.5L15 19Z
macwindow.badge.plus	$W|M12 12v6m-3-3h6
macwindow.on.rectangle	M7 7V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-2|M3 9a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z
magnifyingglass	M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16Z|M21 21l-4.35-4.35
mappin.and.ellipse	M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z|M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z
menubar.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M3 8h18|M7 5.5h.01M10 5.5h.01
mic.fill	M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z|M19 10v2a7 7 0 0 1-14 0v-2|M12 19v3
minus	M5 12h14
minus.circle	$C|M8 12h8
minus.circle.fill	$C|M8 12h8
minus.magnifyingglass	M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16Z|M21 21l-4.35-4.35|M8 11h6
minus.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8 12h8
network	$C|M2 12h20|M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10Z
note.text	M4 4a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12l-4 4H6a2 2 0 0 1-2-2Z|M8 8h8M8 12h8M8 16h5
paperclip	M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48
pause.circle	$C|M10 15V9M14 15V9
pencil	M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z
person.crop.circle	$C|M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M6.5 18.5a6 6 0 0 1 11 0
photo	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8.5 10a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3Z|M21 15l-5-5L5 21
pin	M12 17v5|M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1Z
pin.fill	M12 17v5|M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1Z
pin.slash	M12 17v5|M9 10.76V7H8a2 2 0 0 1 0-4h8a2 2 0 0 1 0 4h-1v3.76|M2 2l20 20
play	M5 3l14 9-14 9V3Z
plus	M5 12h14M12 5v14
plus.bubble	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z|M9 10h6M12 7v6
plus.circle	$C|M8 12h8M12 8v8
plus.magnifyingglass	M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16Z|M21 21l-4.35-4.35|M11 8v6M8 11h6
plus.square.on.square	M8 8V5a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-3|M3 10a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9.5 11.5v6m-3-3h6
power	M12 2v10|M18.4 6.6a9 9 0 1 1-12.77.04
progress.indicator	M12 2v4M12 18v4M4.93 4.93l2.83 2.83M16.24 16.24l2.83 2.83M2 12h4M18 12h4M4.93 19.07l2.83-2.83M16.24 7.76l2.83-2.83
puzzlepiece.extension	M19.439 7.85c-.049.322.059.648.289.878l1.568 1.568c.47.47.706 1.087.706 1.704s-.235 1.233-.706 1.704l-1.611 1.611a.98.98 0 0 1-.837.276c-.47-.07-.802-.48-.968-.925a2.501 2.501 0 1 0-3.214 3.214c.446.166.855.497.925.968a.979.979 0 0 1-.276.837l-1.61 1.61a2.404 2.404 0 0 1-1.705.707 2.402 2.402 0 0 1-1.704-.706l-1.568-1.568a1.026 1.026 0 0 0-.877-.29c-.493.074-.84.504-1.02.968a2.5 2.5 0 1 1-3.237-3.237c.464-.18.894-.527.967-1.02a1.026 1.026 0 0 0-.289-.877l-1.568-1.568A2.402 2.402 0 0 1 1.998 12c0-.617.236-1.234.706-1.704L4.23 8.77c.24-.24.581-.353.917-.303.515.077.877.528 1.073 1.01a2.5 2.5 0 1 0 3.259-3.259c-.482-.196-.933-.558-1.01-1.073-.05-.336.062-.676.303-.917l1.525-1.525A2.402 2.402 0 0 1 12 1.998c.617 0 1.234.236 1.704.706l1.568 1.568c.23.23.556.338.877.29.493-.074.84-.504 1.02-.968a2.5 2.5 0 1 1 3.237 3.237c-.464.18-.894.527-.967 1.02Z
rectangle.3.group	M3 4h7v7H3ZM14 4h7v7h-7ZM3 14h18v6H3Z
rectangle.dashed.badge.record	M5 3h3M10 3h4M16 3h3M3 6v3M3 11v4M21 6v3M5 21h3M10 21h4|M17 17a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z
rectangle.portrait.and.arrow.right	M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4|M16 17l5-5-5-5|M21 12H9
sidebar.left	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9 3v18
slider.horizontal.below.square.and.square.filled	M2 3h8v9H2Z|M14 3h8v9h-8Z|M16 5h4v5h-4Z|M18 5v5|M2 18h4m6 0h10|M9 15a3 3 0 1 0 0 6 3 3 0 1 0 0-6Z
point.topleft.down.curvedto.point.bottomright.up	M5 8v1c0 7 14-1 14 6v1|M5 2a3 3 0 1 0 0 6 3 3 0 1 0 0-6Z|M19 16a3 3 0 1 0 0 6 3 3 0 1 0 0-6Z
slider.horizontal.3	M4 6h16M4 12h16M4 18h16|M8 4v4M16 10v4M10 16v4
sparkles	M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9Z|M19 16l.9 2.1L22 19l-2.1.9L19 22l-.9-2.1L16 19l2.1-.9Z
speaker.wave.2	M11 5 6 9H2v6h4l5 4V5Z|M15.54 8.46a5 5 0 0 1 0 7.07|M19.07 4.93a10 10 0 0 1 0 14.14
square.2.layers.3d	M12 2 2 7l10 5 10-5-10-5Z|M2 17l10 5 10-5|M2 12l10 5 10-5
square.and.arrow.up	M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8|M16 6l-4-4-4 4|M12 2v13
square.and.pencil	M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7|M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5Z
square.grid.2x2	M3 3h7v7H3ZM14 3h7v7h-7ZM14 14h7v7h-7ZM3 14h7v7H3Z
square.on.square	M8 8V5a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-3|M3 10a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z
star	M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z
strikethrough	M16 4H9a3 3 0 0 0-2.83 4M14 12a4 4 0 0 1 0 8H6M4 12h16
terminal	M4 17l6-6-6-6|M12 19h8
text.bubble	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z|M7 8h10M7 12h7
text.cursor	M17 22h-1a4 4 0 0 1-4-4V6a4 4 0 0 1 4-4h1|M7 22h1a4 4 0 0 0 4-4v-1M7 2h1a4 4 0 0 1 4 4v1|M9 12h6
text.page	$D|M8 13h8M8 17h8M8 9h2
text.quote	M17 6H3M21 12H8M21 18H8M3 12v6
trash	M3 6h18|M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6|M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2|M10 11v6M14 11v6
trash.slash	M3 6h18|M19 6v10M5 6v14a2 2 0 0 0 2 2h10|M2 2l20 20
video.fill	M22 8l-6 4 6 4V8Z|M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z
video.slash	M22 8l-6 4 6 4V8Z|M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8|M2 2l20 20
wand.and.sparkles	M15 4V2m0 14v-2M8 9h2m10 0h2m-4.2-3.8L19 4m-8.2 9.8L9 15m0-11 1.8 1.8m8.2 8.2L20 15|M3 21l9-9
wand.and.stars	M15 4V2m0 14v-2M8 9h2m10 0h2m-4.2-3.8L19 4m-8.2 9.8L9 15m0-11 1.8 1.8m8.2 8.2L20 15|M3 21l9-9
waveform	M2 10v4M6 6v12M10 3v18M14 8v8M18 5v14M22 10v4
wrench.and.screwdriver	M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76Z
xmark	M18 6 6 18M6 6l12 12
xmark.circle	$C|M15 9l-6 6M9 9l6 6
xmark.circle.fill	$C|M15 9l-6 6M9 9l6 6
list.clipboard	M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2|M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1Z|M9 12h6M9 16h6
arrow.right.doc.on.clipboard	M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2|M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1Z|M9 13h6m-2.5-2.5L15 13l-2.5 2.5
doc.text.magnifyingglass	M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h6|M14 2v6h6M8 13h3M8 9h2|M16.5 19a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM19.2 19.2 21.5 21.5
text.magnifyingglass	M3 6h14M3 12h8M3 18h6|M16.5 18a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM19.2 17.2 21.5 19.5
doc.plaintext	$D|M8 13h8M8 17h6
doc.richtext	$D|M8 10h3v3H8ZM13 10h3M13 13h3M8 17h8
text.line.3.summary	M4 6h16M4 12h16M4 18h10
link.badge.plus	M9 17H7A5 5 0 0 1 7 7h2M15 7h2a5 5 0 0 1 4 8M8 12h8|M18 15v6M15 18h6
plus.forwardslash.minus	M7 4v6M4 7h6|M19 5 5 19|M14 17h6
calendar.badge.plus	M21 12V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h7|M16 2v4M8 2v4M3 10h18|M18 15v6M15 18h6
calendar.badge.clock	M21 11V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h6|M16 2v4M8 2v4M3 10h18|M17.5 21.5a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM17.5 15.5v2l1.3 1.3
note.text.badge.plus	M12 20H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v6|M8 9h8M8 13h4|M18 15v6M15 18h6
plus.rectangle.on.rectangle	M8 7V5a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-2|M3 9a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9.5 10.5v6M6.5 13.5h6
rectangle.stack.badge.plus	M4 8h16M6 4h12|M3 10a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 11v6M9 14h6
square.and.arrow.down	M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8|M8 10l4 4 4-4|M12 2v12
book.closed	M4 19.5A2.5 2.5 0 0 1 6.5 17H20|M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z
camera	M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2Z|M12 17a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z
bolt	M13 2 3 14h9l-1 8 10-12h-9l1-8Z
icloud	$L
bell.slash	M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18M13.73 21a2 2 0 0 1-3.46 0|M2 2l20 20
mic.slash	M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z|M19 10v2a7 7 0 0 1-14 0v-2M12 19v3|M2 2l20 20
moon.zzz	M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79Z|M15 4h4l-4 4h4
speaker	M11 5 6 9H2v6h4l5 4V5Z
speaker.slash	M11 5 6 9H2v6h4l5 4V5Z|M2 2l20 20
speaker.minus	M11 5 6 9H2v6h4l5 4V5Z|M16 12h6
speaker.plus	M11 5 6 9H2v6h4l5 4V5Z|M19 9v6M16 12h6
speaker.wave.1	M11 5 6 9H2v6h4l5 4V5Z|M15.54 8.46a5 5 0 0 1 0 7.07
speaker.wave.3	M11 5 6 9H2v6h4l5 4V5Z|M15.54 8.46a5 5 0 0 1 0 7.07|M19.07 4.93a10 10 0 0 1 0 14.14
playpause	M5 5l8 7-8 7V5Z|M16 5v14M20 5v14
backward.end	M19 20 9 12l10-8v16Z|M5 19V5
forward.end	M5 4l10 8-10 8V4Z|M19 5v14
eject	M5 14l7-8 7 8H5Z|M5 18h14
arrow.left	M19 12H5|M12 19l-7-7 7-7
arrow.left.and.right	M4 12h16|M8 8l-4 4 4 4|M16 8l4 4-4 4
arrow.left.arrow.right	M4 8h16M16 4l4 4-4 4|M20 16H4M8 12l-4 4 4 4
arrow.up.and.down	M12 4v16|M8 8l4-4 4 4|M8 16l4 4 4-4
arrow.up.arrow.down.circle	$C|M9.5 15V9m-2.5 2.5L9.5 9l2.5 2.5|M14.5 9v6m-2.5-2.5 2.5 2.5 2.5-2.5
arrow.left.to.line	M4 5v14|M20 12H8M12 8l-4 4 4 4
arrow.right.to.line	M20 5v14|M4 12h12M12 8l4 4-4 4
arrow.up.to.line	M5 4h14|M12 20V8M8 12l4-4 4 4
arrow.down.to.line	M5 20h14|M12 4v12M8 12l4 4 4-4
arrow.up.left.and.arrow.down.right	M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7
arrow.up.left.and.arrow.down.right.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M13 7h4v4M11 17H7v-4M17 7l-4 4M7 17l4-4
chevron.backward.2	M11 17l-5-5 5-5|M18 17l-5-5 5-5
chevron.forward.2	M6 17l5-5-5-5|M13 17l5-5-5-5
circle.dashed	M10 2.2a10 10 0 0 1 4 0M18.4 4.3a10 10 0 0 1 2.8 2.8M21.8 10a10 10 0 0 1 0 4M21.2 16.9a10 10 0 0 1-2.8 2.8M14 21.8a10 10 0 0 1-4 0M5.6 19.7a10 10 0 0 1-2.8-2.8M2.2 14a10 10 0 0 1 0-4M2.8 7.1a10 10 0 0 1 2.8-2.8
circle.dotted	M12 2h.01M17 3.3h.01M20.7 7h.01M22 12h.01M20.7 17h.01M17 20.7h.01M12 22h.01M7 20.7h.01M3.3 17h.01M2 12h.01M3.3 7h.01M7 3.3h.01
circle.lefthalf	$C|M12 2v20|M12 7H6.8M12 10.5H4.6M12 14H4.6M12 17.5H6.8
circle.slash	$C|M4.93 4.93l14.14 14.14
eye.circle	$C|M6.5 12s2.2-3.5 5.5-3.5 5.5 3.5 5.5 3.5-2.2 3.5-5.5 3.5S6.5 12 6.5 12Z
eye.slash.circle	$C|M6.5 12s2.2-3.5 5.5-3.5 5.5 3.5 5.5 3.5M8 8l8 8
externaldrive.connected.to.line.below	M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z|M12 14v6M5 20h14
rectangle.split.3x1	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9 3v18M15 3v18
rectangle.on.rectangle.angled	M8 8V5a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-3|M3 10a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z
squares.leading.rectangle	M3 4h5v4H3ZM3 10h5v4H3ZM3 16h5v4H3Z|M11 4h10v16H11Z
switch.2	M3 8h18M8 5a3 3 0 1 0 0 6 3 3 0 0 0 0-6Z|M3 16h18M16 13a3 3 0 1 0 0 6 3 3 0 0 0 0-6Z
rectangle.lefthalf	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 3v18
rectangle.righthalf	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 3v18
rectangle.tophalf	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M3 12h18
rectangle.bottomhalf	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M3 12h18
rectangle.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 6h12v12H6Z
rectangle.center.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M7 7h10v10H7Z
rectangle.lefthalf.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 6h6v12H6Z
rectangle.righthalf.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 6h6v12h-6Z
rectangle.leadingthird.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 6h4v12H6Z
rectangle.trailingthird.inset	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M14 6h4v12h-4Z
rectangle.inset.topleading	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 6h6v6H6Z
rectangle.inset.toptrailing	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 6h6v6h-6Z
rectangle.inset.bottomleading	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 12h6v6H6Z
rectangle.inset.bottomtrailing	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 12h6v6h-6Z
capsule	M8 5h8a7 7 0 0 1 0 14H8a7 7 0 0 1 0-14Z
plusminus	M12 4v8M8 8h8M8 18h8
ellipsis	M5 12a1.5 1.5 0 1 0 0-.01Z|M12 12a1.5 1.5 0 1 0 0-.01Z|M19 12a1.5 1.5 0 1 0 0-.01Z
hand.tap	M12 11V5a2 2 0 0 1 4 0v6|M8 13v-2a2 2 0 0 1 4 0|M8 13c0 5 2 8 6 8s6-3 6-8v-2
drop.fill	M12 3C12 3 6 10 6 14a6 6 0 0 0 12 0c0-4-6-11-6-11Z
menubar.dock.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M3 16h18
textformat	M4 18L9 6l5 12M6 14h6|M16 14a2 2 0 1 0 4 0v-2h-2a2 2 0 0 0-2 2Z|M20 12v6
chart.bar.fill	M4 20V14h4v6Z|M10 20V9h4v11Z|M16 20V4h4v16Z
rays	M12 2v4M12 18v4M4.93 4.93l2.83 2.83M16.24 16.24l2.83 2.83M2 12h4M18 12h4M4.93 19.07l2.83-2.83M16.24 7.76l2.83-2.83
sun.min	M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8Z|M12 4v1M12 19v1M4 12h1M19 12h1
sun.max	M12 7a5 5 0 1 0 0 10 5 5 0 0 0 0-10Z|M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41
speaker.fill	M5 9h4l5-4v14l-5-4H5Z
speaker.wave.3.fill	M4 9h4l5-4v14l-5-4H4Z|M16 9a4 4 0 0 1 0 6|M19 6a8 8 0 0 1 0 12
house	M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1Z
house.fill	M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1Z
person	M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z|M5 20a7 7 0 0 1 14 0
person.fill	M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z|M5 20a7 7 0 0 1 14 0
star.fill	M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z
bell.fill	M18 8a6 6 0 1 0-12 0c0 7-3 9-3 9h18s-3-2-3-9|M10.3 21a2 2 0 0 0 3.4 0
paintbrush.fill	M18.37 2.63L14 7l-1.59-1.59a2 2 0 0 0-2.82 0L8 7l9 9 1.59-1.59a2 2 0 0 0 0-2.82L17 10l4.37-4.37a2.12 2.12 0 1 0-3-3Z|M9 8c-2 3-4 3.5-7 4l8 10c2-1 6-5 6-7
iphone	M7 3a2 2 0 0 1 2-2h6a2 2 0 0 1 2 2v18a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2Z|M11 19h2
heart.fill	M12 20s-7-4.5-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.5-7 10-7 10Z
list.bullet.below.rectangle	M4 4h16v6H4Z|M4 14h2M9 14h11M4 19h2M9 19h11
lightbulb	M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5|M9 18h6|M10 22h4
graduationcap	M21.42 10.922a1 1 0 0 0-.019-1.838L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.832l8.57 3.908a2 2 0 0 0 1.66 0Z|M22 10v6|M6 12.5V16a6 3 0 0 0 12 0v-3.5
pencil.and.outline	M17 3a2.83 2.83 0 1 1 4 4L9.5 18.5 5 20l1.5-4.5Z|M4 21h16
chart.bar	M4 20V14h4v6Z|M10 20V9h4v11Z|M16 20V4h4v16Z
character.bubble	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z|M9 13l3-7 3 7|M10.2 11h3.6
ladybug	M8 9a4 4 0 0 1 8 0v1H8Z|M6 10h12v4a6 6 0 0 1-12 0Z|M12 10v10|M3 11l3 1M21 11l-3 1M3 16l3-1M21 16l-3-1M9 5 7 3M15 5l2-2
paintbrush	M18.37 2.63 14 7l-1.59-1.59a2 2 0 0 0-2.82 0L8 7l9 9 1.59-1.59a2 2 0 0 0 0-2.82L17 10l4.37-4.37a2.12 2.12 0 1 0-3-3Z|M9 8c-2 3-4 3.5-7 4l8 10c2-1 6-5 6-7
megaphone	M3 11l18-5v12L3 14v-3Z|M11.6 16.8a3 3 0 1 1-5.8-1.6
envelope	M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M22 7l-10 6L2 7
briefcase	M4 7h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Z|M16 7V5a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v2|M2 13h20
cart	M1 2h3l2.68 12.39a2 2 0 0 0 2 1.61h9.72a2 2 0 0 0 2-1.61L22 6H6|M9 20a1 1 0 1 0 0 2 1 1 0 0 0 0-2Z|M18 20a1 1 0 1 0 0 2 1 1 0 0 0 0-2Z
flag	M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1Z|M4 22v-7
leaf	M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z|M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12
arrow.down.right.and.arrow.up.left	M4 4l6 6M10 5v5H5|M20 20l-6-6M14 19v-5h5
arrow.up.circle	$C|M12 16V8|M8 12l4-4 4 4
bookmark	M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z
bubble.left.and.text.bubble.right	M13 8a2 2 0 0 1-2 2H6l-4 3V4a2 2 0 0 1 2-2h7a2 2 0 0 1 2 2Z|M10 14v2a2 2 0 0 0 2 2h6l4 3V11a2 2 0 0 0-2-2h-4|M13 13h5M13 15.5h3.5
building.2	M6 22V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v18Z|M6 12H4a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h2|M18 9h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-2|M10 6h4M10 10h4M10 14h4M10 18h4
checkmark.seal	M12 2l2.4 1.8 3-.4.9 2.9 2.5 1.7-1.1 2.8 1.1 2.8-2.5 1.7-.9 2.9-3-.4L12 22l-2.4-1.8-3 .4-.9-2.9-2.5-1.7 1.1-2.8-1.1-2.8 2.5-1.7.9-2.9 3 .4Z|M9 12l2 2 4-4
cloud	$L
creditcard	M3 5h18a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2Z|M1 10h22
cube	M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z|M3.3 7L12 12l8.7-5M12 22V12
desktopcomputer	M3 4h18a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M8 21h8M12 18v3
display	M3 4h18a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M8 21h8M12 18v3
display.2	M2 6h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H2a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z|M8 6V4a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-4|M6 21h6M9 18v3
flame	M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.38-.5-2-1-3-1.072-2.143-.224-4.054 2-6 .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.153.433-2.294 1-3a2.5 2.5 0 0 0 2.5 2.5Z
laptopcomputer	M4 5h16a2 2 0 0 1 2 2v9H2V7a2 2 0 0 1 2-2Z|M1 19h22
lock	M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2Z|M7 11V7a5 5 0 0 1 10 0v4
map	M3 6l6-3 6 3 6-3v15l-6 3-6-3-6 3Z|M9 3v15M15 6v15
message	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z
moon	M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79Z
music.note	M9 18V5l12-2v13|M6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M18 19a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z
person.2	M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z|M2 20a7 7 0 0 1 14 0|M16 3.13a4 4 0 0 1 0 7.75|M22 20a7 7 0 0 0-4-6.3
play.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M10 8l6 4-6 4Z
rectangle.split.1x2	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M3 12h18
rectangle.split.2x1	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 3v18
square.split.2x1	M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z|M12 4v16
scissors	M6 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M20 4 8.12 15.88M14.47 14.48 20 20M8.12 8.12 12 12
server.rack	M3 4h18a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M3 12h18a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2Z|M6 8h.01M6 16h.01
shippingbox	M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z|M7.5 4.21l9 5.19M3.3 7L12 12l8.7-5M12 22V12
tag	M12 2H2v10l9.29 9.29a2.4 2.4 0 0 0 3.42 0l6.58-6.58a2.4 2.4 0 0 0 0-3.42Z|M7 7h.01
text.append	M4 6h16M4 12h16M4 18h9|M18 15v6M15 18h6
text.badge.checkmark	M4 6h16M4 12h11M4 18h8|M15 17l2 2 4-4
theatermasks	M4 4h10v6a5 5 0 0 1-10 0Z|M14 9h6v6a5 5 0 0 1-9.5 2|M7 8h.01M11 8h.01M7.5 11.5a2.5 2.5 0 0 0 3 0
video	M22 8l-6 4 6 4V8Z|M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z
wrench	M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76Z
bluetooth	M6.5 6.5l11 11L12 23V1l5.5 5.5-11 11
questionmark.circle	$C|M9.5 9.5a2.5 2.5 0 0 1 4.5 1.5c0 1.5-2 2-2 3.5|M12 17.5h.01
exclamationmark.circle	$C|M12 8v5M12 16.5h.01
arrow.left.circle	$C|M16 12H8|M12 8l-4 4 4 4
arrow.right.circle	$C|M8 12h8|M12 8l4 4-4 4
arrow.up.and.down.and.arrow.left.and.right	M12 2v20M2 12h20M9 5l3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3
arrow.triangle.2.circlepath	M21 12a9 9 0 0 0-15.5-6.3L3 8M3 3v5h5|M3 12a9 9 0 0 0 15.5 6.3L21 16M21 21v-5h-5
arrow.trianglehead.2.clockwise	M21 12a9 9 0 0 0-15.5-6.3L3 8M3 3v5h5|M3 12a9 9 0 0 0 15.5 6.3L21 16M21 21v-5h-5
arrow.up.right.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9 15l6-6M10 9h5v5
arrow.uturn.forward	M15 14l5-5-5-5|M20 9H9.5a5.5 5.5 0 0 0 0 11H13
chevron.up.chevron.down	M8 9l4-4 4 4|M8 15l4 4 4-4
pause	M6 4h4v16H6ZM14 4h4v16h-4Z
bubble.left	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z
lock.open	M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2Z|M7 11V7a5 5 0 0 1 9.9-1
bell	M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9|M10.3 21a2 2 0 0 0 3.4 0
bell.badge	M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9|M10.3 21a2 2 0 0 0 3.4 0|M19 4a2 2 0 1 0 0 .01Z
rectangle.split.2x2	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 3v18M3 12h18
rectangle.stack	M4 8h16M6 4h12|M3 10a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z
rectangle.2.swap	M3 5h10v8H3ZM11 11h10v8H11Z
sidebar.right	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M15 3v18
square.3.layers.3d	M12 2 2 7l10 5 10-5-10-5Z|M2 17l10 5 10-5|M2 12l10 5 10-5
square.grid.3x3	M4 4h4v4H4ZM10 4h4v4h-4ZM16 4h4v4h-4ZM4 10h4v4H4ZM10 10h4v4h-4ZM16 10h4v4h-4ZM4 16h4v4H4ZM10 16h4v4h-4ZM16 16h4v4h-4Z
plus.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M12 8v8M8 12h8
xmark.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M9 9l6 6M15 9l-6 6
checkmark.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8 12l3 3 5-5
doc.badge.plus	$D|M12 11v6M9 14h6
folder.badge.plus	M4 20h16a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.93a2 2 0 0 1-1.66-.9l-.82-1.2A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13c0 1.1.9 2 2 2Z|M12 10v6M9 13h6
person.circle	$C|M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M6.5 18.5a6 6 0 0 1 11 0
play.circle	$C|M10 8l6 4-6 4V8Z
text.alignleft	M3 6h18M3 12h12M3 18h16
text.aligncenter	M3 6h18M6 12h12M4 18h16
text.alignright	M3 6h18M9 12h12M5 18h16
chart.pie	$C|M12 2v10l8.5 5
hand.raised	M18 11V6a2 2 0 0 0-4 0v4M14 10V4a2 2 0 0 0-4 0v6M10 10V5a2 2 0 0 0-4 0v9l-1.5-1.5a2 2 0 0 0-2.8 2.8L7 21h9a5 5 0 0 0 5-5v-5a2 2 0 0 0-3 0Z
hand.thumbsup	M7 10v12M15 5.88 14 10h5.83a2 2 0 0 1 1.92 2.56l-2.33 8A2 2 0 0 1 17.5 22H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2h2.76a2 2 0 0 0 1.79-1.11L12 2a3.13 3.13 0 0 1 3 3.88Z
hand.thumbsdown	M17 14V2M9 18.12 10 14H4.17a2 2 0 0 1-1.92-2.56l2.33-8A2 2 0 0 1 6.5 2H20a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-2.76a2 2 0 0 0-1.79 1.11L12 22a3.13 3.13 0 0 1-3-3.88Z
bolt.slash	M13 2 3 14h9l-1 8 10-12h-9l1-8Z|M2 2l20 20
star.slash	M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z|M2 2l20 20
heart.slash	M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z|M2 2l20 20
mic	M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z|M19 10v2a7 7 0 0 1-14 0v-2|M12 19v3
drop	M12 3C12 3 6 10 6 14a6 6 0 0 0 12 0c0-4-6-11-6-11Z
text.badge.plus	M3 6h14M3 12h10M3 18h8|M18 14v6M15 17h6
textformat.size	M2 18l4-10 4 10M3.5 14.5h5|M12 18l5-13 5 13M14 13.5h6
paintpalette	M12 2a10 10 0 0 0 0 20 2 2 0 0 0 2-2 1.7 1.7 0 0 0-.44-1.15 1.7 1.7 0 0 1 1.26-2.85H17a5 5 0 0 0 5-5c0-4.97-4.48-9-10-9Z|M7.5 10.5a1 1 0 1 0 0-.01Z|M11.5 7.5a1 1 0 1 0 0-.01Z|M16.5 9.5a1 1 0 1 0 0-.01Z|M8.5 15.5a1 1 0 1 0 0-.01Z
nosign	$C|M4.93 4.93l14.14 14.14
gearshape.2	M9 12a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5Z|M9 4v1.5M9 13.5V15M3.5 9.5H5M13 9.5h1.5M5.1 5.6l1.1 1.1M11.8 12.3l1.1 1.1M12.9 5.6l-1.1 1.1M6.2 12.3l-1.1 1.1|M16.5 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4Z|M16.5 12.5V14M16.5 20v1.5M12 17h1.5M19.5 17H21
questionmark.app.dashed	M5 3h4M15 3h4M5 21h4M15 21h4M3 5v4M3 15v4M21 5v4M21 15v4|M9.5 9.5a2.5 2.5 0 0 1 4.5 1.5c0 1.5-2 2-2 3.5|M12 17.5h.01
arrow.uturn.backward.circle.fill	$C|M9 14l-3-3 3-3|M6 11h7a3 3 0 1 1 0 6h-2
photo.badge.exclamationmark	M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v8M4 5v14a2 2 0 0 0 2 2h7|M4 16l4-4 4 4|M18 14v4m0 3h.01
text.viewfinder	M4 7V5a1 1 0 0 1 1-1h2M20 7V5a1 1 0 0 0-1-1h-2M4 17v2a1 1 0 0 0 1 1h2M20 17v2a1 1 0 0 1-1 1h-2|M8 9h8M8 12h8M8 15h5
pin.slash.fill	M12 17v5|M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V17h14v-1.76|M2 2l20 20
pencil.and.list.clipboard	M9 4h6a1 1 0 0 1 1 1v1H8V5a1 1 0 0 1 1-1Z|M8 5H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h6|M16 5h2a2 2 0 0 1 2 2v4|M14 20l5-5 2 2-5 5-3 1 1-3Z
stop	M6 6h12a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z
square.stack.3d.up	M12 3 2.5 8l9.5 5 9.5-5Z|M2.5 13 12 18l9.5-5|M2.5 17.5 12 22.5l9.5-5
rotate.right	M21 12a9 9 0 1 1-2.64-6.36L21 8|M21 3v5h-5
timer	M10 2h4|M12 14l3-3|M12 6a8 8 0 1 0 0 16 8 8 0 1 0 0-16Z
moon.stars	M20.5 14.5A8.5 8.5 0 0 1 9.5 3.5a8.5 8.5 0 1 0 11 11Z|M18 3v4M16 5h4|M14 8v2M13 9h2
cloud.rain	$L|M8 19v3M12 19v3M16 19v3
water.waves	M2 9c2-2 4-2 6 0s4 2 6 0 4-2 6 0|M2 15c2-2 4-2 6 0s4 2 6 0 4-2 6 0
camera.filters	M4 8h3l1.5-2h7L17 8h3a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2Z|M9 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M12 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z|M15 13a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z
crop.rotate	M7 3v12a2 2 0 0 0 2 2h12|M3 7h12a2 2 0 0 1 2 2v12|M13 5a5 5 0 0 1 8 3|M21 3v5h-5
rectangle.dashed	M5 3h4M15 3h4M21 5v4M21 15v4M19 21h-4M9 21H5M3 19v-4M3 9V5
eraser	M14.5 3a2 2 0 0 1 1.4.6l4.5 4.5a2 2 0 0 1 0 2.8l-9.2 9.2a2 2 0 0 1-1.4.6H5a2 2 0 0 1-2-2v-5a2 2 0 0 1 .6-1.4l9.3-9.3A2 2 0 0 1 14.5 3Z|M7 10l7 7
rectangle.on.rectangle	M7 7V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-2|M3 9a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z
scribble	M3 15c2-4 4 4 6 0s4 4 6 0 4 4 6 0
camera.aperture	M12 4a8 8 0 1 0 0 16 8 8 0 1 0 0-16Z|M9 7h6l3 5-3 5H9l-3-5Z
thermometer	M14 14.76V5a2 2 0 1 0-4 0v9.76a4 4 0 1 0 4 0Z|M12 8v7
eyedropper.halffull	M17.5 3a2.5 2.5 0 0 1 3.5 3.5L9 18.5 3.5 20.5 5.5 15Z|M6 15l3 3
chart.xyaxis.line	M3 3v18h18|M6 15l4-4 3 3 6-7
circle.circle	$C|M12 6a6 6 0 1 0 0 12 6 6 0 1 0 0-12Z
circle.grid.cross	$C|M8 3v18M16 3v18|M3 12h18
circle.lefthalf.filled.stripe	$C|M12 2v20|M12 6H7M12 10H5M12 14H5M12 18H7
dot.square	M4 4h16v16H4Z|M12 12h.01
random	M2 6h4l12 12h4|M18 4l4 4-4 4|M2 18h4l4-4|M14 10l4-4h4|M18 16l4 4-4 4
rectangle.badge.xmark	M21 11V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h7|M18 15a4 4 0 1 0 0 8 4 4 0 0 0 0-8Z|M16.5 16.5l3 3M19.5 16.5l-3 3
ripple.wave	M12 20h.01|M8 17a6 6 0 0 1 8 0|M5 14a10 10 0 0 1 14 0|M2 11a14 14 0 0 1 20 0
rotate.left	M3 12a9 9 0 1 0 2.64-6.36L3 8|M3 3v5h5
sharp.points	M12 2l2 6 6 2-6 2-2 6-2-6-6-2 6-2Z|M5 5l1.5 1.5M19 5l-1.5 1.5M5 19l1.5-1.5M19 19l-1.5-1.5
snowflake	M12 2v20M4 7l16 10M20 7 4 17|M9 4l3 2 3-2M9 20l3-2 3 2
square.dashed	M9 3h6M21 9v6M15 21H9M3 15V9|M6 3H5a2 2 0 0 0-2 2v1M18 3h1a2 2 0 0 1 2 2v1M21 18v1a2 2 0 0 1-2 2h-1M6 21H5a2 2 0 0 1-2-2v-1
square.max	M4 4h16v16H4Z|M9 9h6v6H9Z
square.min	M9 9h6v6H9Z
square.on.circle	$C|M8 8h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2Z
squeeze	M4 12h6M14 12h6|M8 8l-4 4 4 4M16 8l4 4-4 4|M9 4v16M15 4v16
tornado	M4 5h16M6 9h12M8 13h8M10 17h4|M12 21h.01
waveform.path	M2 12h20|M4 9v6M8 6v12M12 3v18M16 7v10M20 10v4
wind	M3 8h11a3 3 0 1 0-3-3|M3 12h16a3 3 0 1 1-3 3|M3 16h8
app.badge	M14 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8|M19 2a3 3 0 1 0 0 6 3 3 0 1 0 0-6Z
archivebox	M2 4a1 1 0 0 1 1-1h18a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1Z|M4 8v11a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8|M10 12h4
arrow.right.square	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M8 12h8|M12 8l4 4-4 4
arrow.triangle.turn.up.right.diamond	M12 2.5 21.5 12 12 21.5 2.5 12Z|M9 15v-3a2 2 0 0 1 2-2h4|M13 8l2 2-2 2
bubble.middle.bottom	M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-3.5L12 20.5 9.5 17H6a2 2 0 0 1-2-2Z
chevron.down.circle	$C|M8 10l4 4 4-4
chevron.right.circle	$C|M10 8l4 4-4 4
contextualmenu.and.cursorarrow	M3 3l2.2 7.5 1.7-2.4 2.6-1.4Z|M10 8h9a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2Z|M11.5 12h6M11.5 15h6M11.5 18h4
dock.rectangle	M3 5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z|M6 16h12v2H6Z
ellipsis.circle	$C|M8 12a.75 .75 0 1 0 0-.01Z|M12 12a.75 .75 0 1 0 0-.01Z|M16 12a.75 .75 0 1 0 0-.01Z
envelope.badge	M14 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-7|M2 7l10 6 4-2.4|M19 2.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5Z
exclamationmark.octagon	M7.86 2h8.28L22 7.86v8.28L16.14 22H7.86L2 16.14V7.86Z|M12 8v4.5|M12 16.5h.01
eyedropper	M15.5 3a2.83 2.83 0 0 1 4 4L17 9.5l-4-4Z|M11.5 6.5l6 6|M13.5 8.5 5 17l-1.5 3.5L7 19l8.5-8.5
filemenu.and.selection	M4 4a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z|M4 9h16v4H4Z|M8 6h8|M8 16h8
flag.slash	M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1Z|M4 22v-7|M2 2l20 20
gauge.medium	M4.93 18.5a9 9 0 1 1 14.14 0|M12 14a1.5 1.5 0 1 0 0 3 1.5 1.5 0 1 0 0-3Z|M12 14l4-5
line.3.horizontal	M4 6h16M4 12h16M4 18h16
list.bullet.rectangle.portrait	M5 3a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v18a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2Z|M8.5 7h.01M11.5 7h4.5M8.5 12h.01M11.5 12h4.5M8.5 17h.01M11.5 17h4.5
lock.doc	$D|M9 14h6a1 1 0 0 1 1 1v3a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1v-3a1 1 0 0 1 1-1Z|M10 14v-1.5a2 2 0 0 1 4 0V14
newspaper	M4 20h14a2 2 0 0 0 2-2V5a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1v13a2 2 0 0 1-2 2Z|M4 20a2 2 0 0 1-2-2V9a1 1 0 0 1 1-1h3|M10 8h6v3h-6Z|M10 14h6M10 17h4
pencil.circle	$C|M14.5 7.5l2 2-6 6-2.5.5.5-2.5Z
plusminus.circle	$C|M12 6.5v5M9.5 9h5|M9.5 15.5h5
rectangle.and.hand.point.up.left	M5 3h10a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2h-1M5 3a2 2 0 0 0-2 2v3a2 2 0 0 0 2 2h3|M10.5 15V8.5a1.5 1.5 0 0 1 3 0V12h3a2 2 0 0 1 2 2v2.5a4.5 4.5 0 0 1-4.5 4.5H12a4 4 0 0 1-3.4-1.9L7.4 17a1.5 1.5 0 0 1 2.3-1.9Z
safari	$C|M16.24 7.76l-2.12 6.36-6.36 2.12 2.12-6.36Z
scribble.variable	M3 16c2-5 5-8 8-6s-2 7 1 8 6-6 9-10|M4 20h16
selection.pin.in.out	M5 5a2 2 0 1 0 0-.01Z|M5 7v7|M19 19a2 2 0 1 0 0-.01Z|M19 17v-7|M9 9h6M9 12h6M9 15h6
swatchpalette	M4 4a1.5 1.5 0 0 1 1.5-1.5h3A1.5 1.5 0 0 1 10 4v15a3 3 0 0 1-6 0Z|M10 10.5l4.2-4.2a1.5 1.5 0 0 1 2.12 0l2.12 2.12a1.5 1.5 0 0 1 0 2.12L10 19|M9.5 16h10a1.5 1.5 0 0 1 1.5 1.5v3a1.5 1.5 0 0 1-1.5 1.5H7|M7 19h.01
textformat.abc	M3.5 14a2.2 2.2 0 1 0 4.4 0 2.2 2.2 0 1 0-4.4 0ZM7.9 11.8v4.4|M10.8 7.5v8.7M10.8 14a2.2 2.2 0 1 0 4.4 0 2.2 2.2 0 1 0-4.4 0Z|M20.8 12.4a2.2 2.2 0 1 0 0 3.2
tray	M5.45 5.11 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11Z|M2 12h6l2 3h4l2-3h6
underline	M6 4v7a6 6 0 0 0 12 0V4|M4 20h16
wifi	M12 19h.01|M8.5 15.5a5 5 0 0 1 7 0|M5 12a10 10 0 0 1 14 0|M2 8.5a15 15 0 0 1 20 0
wifi.slash	M12 19h.01|M8.5 15.5a5 5 0 0 1 7 0|M5 12a10 10 0 0 1 14 0|M2 8.5a15 15 0 0 1 20 0|M2 2l20 20
camera.viewfinder	M2 8V5a3 3 0 0 1 3-3h3M16 2h3a3 3 0 0 1 3 3v3M22 16v3a3 3 0 0 1-3 3h-3M8 22H5a3 3 0 0 1-3-3v-3|M6 11q0-1.5 1.5-1.5H9L10 8h4l1 1.5h1.5Q18 9.5 18 11v4q0 1.5-1.5 1.5h-9Q6 16.5 6 15Z|M14 12.5a2 2 0 1 1-4 0 2 2 0 1 1 4 0Z
doc.questionmark	M6 1.5h12q2 0 2 2v17q0 2-2 2H6q-2 0-2-2v-17q0-2 2-2Z|M9.5 7.5c0-3.4 5-3.4 5 0 0 2-2.5 1.8-2.5 4M12 14h.01M8 18h8
gauge.with.dots.needle.67percent	M3 18a10 10 0 1 1 18 0|M5 13h.1M7 8.5h.1M12 6.5h.1M19 13h.1|M14 15a2 2 0 1 1-4 0 2 2 0 1 1 4 0ZM13 13.5l4-6
list.bullet.indent	M2 5h.3M7 5h15M5 12h.3M10 12h12M8 19h.3M13 19h9
person.badge.minus	M14 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0ZM11 14c-4.5-.5-9 2.2-9 6h9|M22.5 17.5a4.5 4.5 0 1 1-9 0 4.5 4.5 0 1 1 9 0ZM16 17.5h4
person.crop.circle.badge.checkmark	M3 11a9.5 9.5 0 1 1 10 10|M15.5 9a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM11 14q6-1 8 4|M11.5 17.5a5 5 0 1 1-10 0 5 5 0 1 1 10 0ZM4 17.5l1.5 1.5 3.5-3.5
rectangle.arrowtriangle.2.outward	M4 7.5h16q1 0 1 1v7q0 1-1 1H4q-1 0-1-1v-7q0-1 1-1Z|M9.5 4 12 1.5 14.5 4ZM9.5 20 12 22.5 14.5 20Z
slider.horizontal.below.rectangle	M5 2.5h14q2 0 2 2V12q0 2-2 2H5q-2 0-2-2V4.5q0-2 2-2Z|M2 19h10m5 0h5M17 19a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0Z
waveform.path.ecg	M1.5 13H6l3-10 4 18 3-12 2 4h4.5


"""

private let _filledSFSymbolTable: StaticString = """
stop.fill	M6 6h12a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z
face.smiling.inverse	$C|M8.6 8.3a1.45 1.45 0 1 0 0 2.9 1.45 1.45 0 1 0 0-2.9Z|M15.4 8.3a1.45 1.45 0 1 0 0 2.9 1.45 1.45 0 1 0 0-2.9Z|M7.65 13.7a.9.9 0 0 1 1.25.25c.75 1.15 1.85 1.75 3.1 1.75s2.35-.6 3.1-1.75a.9.9 0 1 1 1.5 1c-1.1 1.65-2.75 2.55-4.6 2.55s-3.5-.9-4.6-2.55a.9.9 0 0 1 .25-1.25Z
list.clipboard.fill	M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2V3a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v1Z|M9.2 4.4h5.6v1.8H9.2Z|M7.8 9.8h8.4v1.7H7.8Z|M7.8 13.4h8.4v1.7H7.8Z|M7.8 17h5.8v1.7H7.8Z
doc.on.clipboard.fill	M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2V3a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v1Z|M9.2 4.4h5.6v1.8H9.2Z
terminal.fill	M4.5 3h15A2.5 2.5 0 0 1 22 5.5v13a2.5 2.5 0 0 1-2.5 2.5h-15A2.5 2.5 0 0 1 2 18.5v-13A2.5 2.5 0 0 1 4.5 3Z|M6.8 8.3a.95.95 0 0 1 1.34 0l3.1 3.1a.95.95 0 0 1 0 1.34l-3.1 3.1a.95.95 0 1 1-1.34-1.34L9.22 12 6.8 9.64a.95.95 0 0 1 0-1.34Z|M12.3 15.1h5.2a.95.95 0 0 1 0 1.9h-5.2a.95.95 0 0 1 0-1.9Z
gearshape.fill	M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z|M12 8.8a3.2 3.2 0 1 0 0 6.4 3.2 3.2 0 1 0 0-6.4Z
book.closed.fill	M6.5 2H19a1.5 1.5 0 0 1 1.5 1.5v17A1.5 1.5 0 0 1 19 22H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z|M6.5 17.6H19v1.8H6.5a.9.9 0 0 1 0-1.8Z
bolt.fill	M13.6 2 3.6 13.8h7.3L9.8 22l10.6-12h-7.5L13.6 2Z
heart.fill	M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35Z
star.fill	M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z
sparkles	M11.5 2.5l2.1 5.6L19.2 10.2l-5.6 2.1-2.1 5.6-2.1-5.6-5.6-2.1 5.6-2.1Z|M18.8 14.8l1.1 2.6 2.6 1.1-2.6 1.1-1.1 2.6-1.1-2.6-2.6-1.1 2.6-1.1Z
info.circle.fill	$C|M11.1 10.6h1.8v6.4h-1.8Z|M12 6.8a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 1 0 0-2.2Z
checkmark.circle.fill	$C|M16.7 8.8a1 1 0 0 1 0 1.4l-5.3 5.3a1 1 0 0 1-1.4 0l-2.7-2.7a1 1 0 1 1 1.4-1.4l2 2 4.6-4.6a1 1 0 0 1 1.4 0Z
xmark.circle.fill	$C|M8.3 8.3a1 1 0 0 1 1.4 0L12 10.6l2.3-2.3a1 1 0 1 1 1.4 1.4L13.4 12l2.3 2.3a1 1 0 0 1-1.4 1.4L12 13.4l-2.3 2.3a1 1 0 0 1-1.4-1.4l2.3-2.3-2.3-2.3a1 1 0 0 1 0-1.4Z
minus.circle.fill	$C|M7.4 11.1h9.2v1.8H7.4Z
plus.circle.fill	$C|M11.1 7.4h1.8v3.7h3.7v1.8h-3.7v3.7h-1.8v-3.7H7.4v-1.8h3.7Z
arrow.down.circle.fill	$C|M11.1 7.2h1.8v6.2l2.2-2.2a.9.9 0 1 1 1.3 1.3l-3.8 3.8a.9.9 0 0 1-1.2 0l-3.8-3.8a.9.9 0 1 1 1.3-1.3l2.2 2.2Z
folder.fill	M4 20h16a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.93a2 2 0 0 1-1.66-.9l-.82-1.2A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13c0 1.1.9 2 2 2Z
doc.text.fill	M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8l-6-6Z|M8 11.5h8v1.6H8Z|M8 15h8v1.6H8Z|M8 18.2h5.2v1.6H8Z
text.page.fill	M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8l-6-6Z|M8 11.5h8v1.6H8Z|M8 15h8v1.6H8Z|M8 18.2h5.2v1.6H8Z
bubble.left.fill	M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z
bubble.left.and.bubble.right.fill	M14 9a2 2 0 0 1-2 2H6l-4 4V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2Z|M16 9h4a2 2 0 0 1 2 2v11l-4-4h-6a2 2 0 0 1-2-2v-3h4a2 2 0 0 0 2-2Z
square.grid.2x2.fill	M3 4.5A1.5 1.5 0 0 1 4.5 3h5A1.5 1.5 0 0 1 11 4.5v5A1.5 1.5 0 0 1 9.5 11h-5A1.5 1.5 0 0 1 3 9.5Z|M13 4.5A1.5 1.5 0 0 1 14.5 3h5A1.5 1.5 0 0 1 21 4.5v5a1.5 1.5 0 0 1-1.5 1.5h-5A1.5 1.5 0 0 1 13 9.5Z|M3 14.5A1.5 1.5 0 0 1 4.5 13h5a1.5 1.5 0 0 1 1.5 1.5v5A1.5 1.5 0 0 1 9.5 21h-5A1.5 1.5 0 0 1 3 19.5Z|M13 14.5a1.5 1.5 0 0 1 1.5-1.5h5a1.5 1.5 0 0 1 1.5 1.5v5a1.5 1.5 0 0 1-1.5 1.5h-5a1.5 1.5 0 0 1-1.5-1.5Z
camera.fill	M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2Z|M12 9.5a3.8 3.8 0 1 0 0 7.6 3.8 3.8 0 1 0 0-7.6Z
video.fill	M22 7.5 16 11.5v1L22 16.5Z|M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z
lock.fill	M17 11V7a5 5 0 0 0-10 0v4H5a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7a2 2 0 0 0-2-2Zm-8 0V7a3 3 0 0 1 6 0v4Z
person.crop.circle.fill	$C|M12 7a2.8 2.8 0 1 0 0 5.6A2.8 2.8 0 1 0 12 7Z|M6.8 18.2a6.4 6.4 0 0 1 10.4 0A8.2 8.2 0 0 1 12 20a8.2 8.2 0 0 1-5.2-1.8Z
internaldrive.fill	M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z|M4 13.5h16v1.4H4Z|M6.5 16.4a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 1 0 0-2.2Z
trash.fill	M3 6h18v1.8H3Z|M8.5 3.5h7a1 1 0 0 1 1 1V6h-9V4.5a1 1 0 0 1 1-1Z|M5 8h14v11.5a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2Z|M9.2 10.5h1.6v8H9.2Z|M13.2 10.5h1.6v8h-1.6Z
pin.fill	M16 3a1 1 0 0 1 0 2h-1v4.8a2 2 0 0 0 1.1 1.8l1.7.9a1.8 1.8 0 0 1 1.1 1.7V16H13v5.5a1 1 0 0 1-2 0V16H5v-1.8a1.8 1.8 0 0 1 1.1-1.7l1.8-.9A2 2 0 0 0 9 9.8V5H8a1 1 0 0 1 0-2Z
bell.fill	M18 8a6 6 0 0 0-12 0c0 6.5-2.8 8.6-2.8 8.6h17.6S18 14.5 18 8Z|M9.8 18.5a2.3 2.3 0 0 0 4.4 0Z
bell.badge.fill	M17.5 9.2A5.5 5.5 0 0 0 6.5 8c0 6.4-2.8 8.6-2.8 8.6h16.6S17.5 14.4 17.5 9.2Z|M9.8 18.5a2.3 2.3 0 0 0 4.4 0Z|M18.5 3a2.5 2.5 0 1 0 0 5 2.5 2.5 0 1 0 0-5Z
hand.raised.fill	M18 11V6a1.8 1.8 0 0 0-3.6 0v4H14V4a1.8 1.8 0 0 0-3.6 0v6H10V5a1.8 1.8 0 0 0-3.6 0v9l-1.4-1.4a1.8 1.8 0 0 0-2.55 2.55L7 21h9a5 5 0 0 0 5-5v-5a1.8 1.8 0 0 0-3 0Z
icloud.fill	$L
lock.shield.fill	M12 2 4 5.5v6c0 5.1 3.4 9.6 8 11 4.6-1.4 8-5.9 8-11v-6Z|M10.2 11V9.5a1.8 1.8 0 1 1 3.6 0V11h.7a1 1 0 0 1 1 1v3.5a1 1 0 0 1-1 1h-5a1 1 0 0 1-1-1V12a1 1 0 0 1 1-1Zm1.1 0h1.4V9.5a.7.7 0 1 0-1.4 0Z
puzzlepiece.extension.fill	M19.439 7.85c-.049.322.059.648.289.878l1.568 1.568c.47.47.706 1.087.706 1.704s-.235 1.233-.706 1.704l-1.611 1.611a.98.98 0 0 1-.837.276c-.47-.07-.802-.48-.968-.925a2.501 2.501 0 1 0-3.214 3.214c.446.166.855.497.925.968a.979.979 0 0 1-.276.837l-1.61 1.61a2.404 2.404 0 0 1-1.705.707 2.402 2.402 0 0 1-1.704-.706l-1.568-1.568a1.026 1.026 0 0 0-.877-.29c-.493.074-.84.504-1.02.968a2.5 2.5 0 1 1-3.237-3.237c.464-.18.894-.527.967-1.02a1.026 1.026 0 0 0-.289-.877l-1.568-1.568A2.402 2.402 0 0 1 1.998 12c0-.617.236-1.234.706-1.704L4.23 8.77c.24-.24.581-.353.917-.303.515.077.877.528 1.073 1.01a2.5 2.5 0 1 0 3.259-3.259c-.482-.196-.933-.558-1.01-1.073-.05-.336.062-.676.303-.917l1.525-1.525A2.402 2.402 0 0 1 12 1.998c.617 0 1.234.236 1.704.706l1.568 1.568c.23.23.556.338.877.29.493-.074.84-.504 1.02-.968a2.5 2.5 0 1 1 3.237 3.237c-.464.18-.894.527-.967 1.02Z
square.2.layers.3d.fill	M12 3 2.5 8.2 12 13.4l9.5-5.2Z|M2.5 13.8 12 19l9.5-5.2-2.1-1.15L12 16.7l-7.4-4.05Z
arrow.up.arrow.down.circle.fill	$C|M9.3 15.8V9.6l-1.6 1.6a.8.8 0 1 1-1.1-1.1l2.9-2.9a.8.8 0 0 1 1.1 0l2.9 2.9a.8.8 0 1 1-1.1 1.1l-1.5-1.6v6.2a.8.8 0 1 1-1.6 0Z|M14.7 8.2v6.2l1.6-1.6a.8.8 0 1 1 1.1 1.1l-2.9 2.9a.8.8 0 0 1-1.1 0l-2.9-2.9a.8.8 0 1 1 1.1-1.1l1.5 1.6V8.2a.8.8 0 1 1 1.6 0Z
exclamationmark.circle.fill	$C|M11.1 6.8h1.8v6.2h-1.8Z|M12 14.8a1.2 1.2 0 1 0 0 2.4 1.2 1.2 0 1 0 0-2.4Z
questionmark.circle.fill	$C|M9.2 9.4a2.8 2.8 0 1 1 4.6 2.1c-.8.7-1 1.1-1 2.1h-1.7c0-1.5.5-2.3 1.4-3.1a1.2 1.2 0 1 0-1.7-1.1Z|M12 15.1a1.15 1.15 0 1 0 0 2.3 1.15 1.15 0 1 0 0-2.3Z
checkmark.square.fill	M4.5 3h15A1.5 1.5 0 0 1 21 4.5v15a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 19.5v-15A1.5 1.5 0 0 1 4.5 3Z|M16.9 8.2a1 1 0 0 1 0 1.4l-5.6 5.6a1 1 0 0 1-1.4 0l-2.8-2.8a1 1 0 1 1 1.4-1.4l2.1 2.1 4.9-4.9a1 1 0 0 1 1.4 0Z
circle.circle.fill	$C|M12 6a6 6 0 1 0 0 12 6 6 0 1 0 0-12Z
circle.righthalf.filled	$C|M12 2v20|M12 7h5M12 10h7M12 14h7M12 17h5
sharp.points.fill	M12 2l2 6 6 2-6 2-2 6-2-6-6-2 6-2Z
square.fill	M2 2h20v20H2Z
circle.fill	$C
bookmark.fill	M19 21l-7-5-7 5V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z
flag.fill	M5 15s1-1 4-1 5 2 8 2 3-1 3-1V3s-1 1-3 1-5-2-8-2-4 1-4 1Z|M3.5 3a1 1 0 0 1 2 0v18a1 1 0 0 1-2 0Z
play.fill	M6 4.5a1 1 0 0 1 1.5-.86l12 7.5a1 1 0 0 1 0 1.72l-12 7.5A1 1 0 0 1 6 19.5Z
pause.fill	M5.5 4h4a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1Z|M14.5 4h4a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1Z
backward.fill	M11.5 5.5a.8.8 0 0 1 1.3.6v11.8a.8.8 0 0 1-1.3.6L3.2 12.6a.8.8 0 0 1 0-1.2Z|M20.5 5.5a.8.8 0 0 1 1.3.6v11.8a.8.8 0 0 1-1.3.6l-8.3-5.9a.8.8 0 0 1 0-1.2Z
forward.fill	M12.5 5.5a.8.8 0 0 0-1.3.6v11.8a.8.8 0 0 0 1.3.6l8.3-5.9a.8.8 0 0 0 0-1.2Z|M3.5 5.5a.8.8 0 0 0-1.3.6v11.8a.8.8 0 0 0 1.3.6l8.3-5.9a.8.8 0 0 0 0-1.2Z
hand.draw.fill	M14.5 11V5.5a1.5 1.5 0 0 1 3 0v5.5h.5a2 2 0 0 1 2 2v3.5a5 5 0 0 1-5 5h-2a4.5 4.5 0 0 1-3.8-2.1L7.3 16.5a1.5 1.5 0 0 1 2.4-1.8l1.8 1.8V11a1.5 1.5 0 0 1 3 0Z|M3 11.5c1.2-2.2 3.4-3.5 5.8-3.5 1.3 0 2.4.5 3.2 1.3a1 1 0 0 1-1.4 1.4c-.5-.5-1.1-.7-1.8-.7-1.7 0-3.2.9-4 2.4a1 1 0 1 1-1.8-.9Z
swift	M20.6 15.8c.9-2.8.3-6.6-2.5-9.8-.4-.4-.9-.9-1.4-1.3 1.4 2.8 1.5 5.6.3 7.7-2.6-1.8-5.4-4.5-7.4-7.1 1.1 2.6 2.9 5.3 5 7.4-2.8-1.4-5.9-3.6-8.4-6.3 1.3 2.7 3.6 5.4 6.5 7.3-2.6.2-5.4-.5-7.9-2.3 1.9 3.6 5.6 6.2 9.9 6.2 2.1 0 4.1-.6 5.6-1.6 1.2.4 2.2 1.2 2.9 2.3.4-1.5.1-3-.6-4.2Z
checkmark.seal.fill	M12 2l2.4 1.8 3-.4.9 2.9 2.5 1.7-1.1 2.8 1.1 2.8-2.5 1.7-.9 2.9-3-.4L12 22l-2.4-1.8-3 .4-.9-2.9-2.5-1.7 1.1-2.8-1.1-2.8 2.5-1.7.9-2.9 3 .4ZM15.3 8.8l-4.6 4.6-2-2a1 1 0 1 0-1.4 1.4l2.7 2.7a1 1 0 0 0 1.4 0l5.3-5.3a1 1 0 0 0-1.4-1.4Z
checkmark.shield.fill	M12 2l8 3.5v6c0 5.1-3.4 9.6-8 11-4.6-1.4-8-5.9-8-11v-6ZM15.3 8.8l-4.6 4.6-2-2a1 1 0 1 0-1.4 1.4l2.7 2.7a1 1 0 0 0 1.4 0l5.3-5.3a1 1 0 0 0-1.4-1.4Z
xmark.shield.fill	M12 2l8 3.5v6c0 5.1-3.4 9.6-8 11-4.6-1.4-8-5.9-8-11v-6ZM8.3 9.7l2.3 2.3-2.3 2.3a1 1 0 1 0 1.4 1.4L12 13.4l2.3 2.3a1 1 0 0 0 1.4-1.4L13.4 12l2.3-2.3a1 1 0 1 0-1.4-1.4L12 10.6 9.7 8.3a1 1 0 0 0-1.4 1.4Z
xmark.octagon.fill	M7.86 2h8.28L22 7.86v8.28L16.14 22H7.86L2 16.14V7.86ZM8.3 9.7l2.3 2.3-2.3 2.3a1 1 0 1 0 1.4 1.4L12 13.4l2.3 2.3a1 1 0 0 0 1.4-1.4L13.4 12l2.3-2.3a1 1 0 1 0-1.4-1.4L12 10.6 9.7 8.3a1 1 0 0 0-1.4 1.4Z
paintpalette.fill	M12 2c5.52 0 10 4.03 10 9a5 5 0 0 1-5 5h-2.18a1.7 1.7 0 0 0-1.26 2.85A1.7 1.7 0 0 1 14 20a2 2 0 0 1-2 2 10 10 0 0 1 0-20ZM7.5 9.15a1.35 1.35 0 1 0 0 2.7 1.35 1.35 0 1 0 0-2.7ZM11.5 5.65a1.35 1.35 0 1 0 0 2.7 1.35 1.35 0 1 0 0-2.7ZM16.5 8.15a1.35 1.35 0 1 0 0 2.7 1.35 1.35 0 1 0 0-2.7ZM8.5 14.15a1.35 1.35 0 1 0 0 2.7 1.35 1.35 0 1 0 0-2.7Z
circle.lefthalf.filled	M12 2a10 10 0 1 1 0 20 10 10 0 1 1 0-20ZM12 20a8 8 0 0 0 0-16Z
rectangle.inset.filled	M5.5 3h13A2.5 2.5 0 0 1 21 5.5v13a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 18.5v-13A2.5 2.5 0 0 1 5.5 3ZM6 5a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1ZM7.5 6.5h9a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1h-9a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1Z
rectangle.bottomhalf.inset.filled	M5.5 3h13A2.5 2.5 0 0 1 21 5.5v13a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 18.5v-13A2.5 2.5 0 0 1 5.5 3ZM6 5a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1ZM7.5 11.5h9a1 1 0 0 1 1 1v4a1 1 0 0 1-1 1h-9a1 1 0 0 1-1-1v-4a1 1 0 0 1 1-1Z
rectangle.bottomthird.inset.filled	M5.5 3h13A2.5 2.5 0 0 1 21 5.5v13a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 18.5v-13A2.5 2.5 0 0 1 5.5 3ZM6 5a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1ZM7.5 13.5h9a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1h-9a1 1 0 0 1-1-1v-2a1 1 0 0 1 1-1Z
arrow.triangle.branch	M11 22V16Q11 11 6 8L4 11 0 2H10L8 6Q10.8 8 12 11 13.2 8 16 6L14 2H24L20 11 18 8Q13 11 13 16V22Z
wifi.exclamationmark	M1.8 9 0 7q3-3.5 9-4v3Q4.5 6.6 1.8 9ZM5.8 14 4 11.8q2.2-2.2 5-2.6v3.2Q7 13 5.8 14ZM22.2 9 24 7q-3-3.5-9-4v3q4.5.6 7.2 3ZM18.2 14 20 11.8q-2.2-2.2-5-2.6v3.2q2 .6 3.2 1.6ZM10.5 3a1.5 1.5 0 0 1 3 0v10a1.5 1.5 0 0 1-3 0ZM14 19a2 2 0 1 1-4 0 2 2 0 1 1 4 0Z
archivebox.fill	M3 2h18q2 0 2 2v3H1V4q0-2 2-2ZM3 8.5h18V19q0 2-2 2H5q-2 0-2-2ZM9 11a1 1 0 0 0 0 2h6a1 1 0 0 0 0-2Z
arrow.left.and.right.square.fill	M6 1h12q5 0 5 5v12q0 5-5 5H6q-5 0-5-5V6q0-5 5-5ZM3 12l5 5 1.5-1.5L7 13h10l-2.5 2.5L16 17l5-5-5-5-1.5 1.5L17 11H7l2.5-2.5L8 7Z
capsule.inset.filled	M9 3h6a9 9 0 0 1 0 18H9A9 9 0 0 1 9 3ZM9 5a7 7 0 0 0 0 14h6a7 7 0 0 0 0-14ZM9 7h6a5 5 0 0 1 0 10H9A5 5 0 0 1 9 7Z
checkmark.bubble.fill	M6 2h12q5 0 5 5v7q0 5-5 5h-7l-5 4v-4q-5 0-5-5V7q0-5 5-5ZM5.5 11l5 5 8-9-1.8-1.6-6.3 7.1L7.2 9.3Z
ellipsis.circle.fill	M23 12a11 11 0 1 1-22 0 11 11 0 1 1 22 0ZM8.5 12a1.7 1.7 0 1 0-3.4 0 1.7 1.7 0 1 0 3.4 0ZM13.7 12a1.7 1.7 0 1 0-3.4 0 1.7 1.7 0 1 0 3.4 0ZM18.9 12a1.7 1.7 0 1 0-3.4 0 1.7 1.7 0 1 0 3.4 0Z
hand.point.up.left.and.text.fill	M0 2h9v1.7H0ZM0 6h7.5v1.7H0ZM0 10h8.5v1.7H0Z|M12 15 8.4 5.3q-.7-2 1-2.5 1.2-.4 1.9 1.3l3.1 7 .8-.3-.8-2.1q-.5-1.5 1-1.9 1.1-.3 1.7 1.1l1 2.3.7-.3-.7-1.8q-.4-1.3.9-1.6 1-.3 1.6 1l2.6 6.2q2 5.6-3 8-4.7 2.2-8.5-1.4l-5-5.1q-1.1-1.4.2-2.4 1-.7 2.4.3Z
hand.tap.fill	M1 8a7 7 0 0 1 14 0h-2a5 5 0 1 0-10 0Z|M10.5 15 6.3 8a1.7 1.7 0 0 1 3-1.7L13 12q0-3 3-2 1-2 3 0 2-1 3 2l1 4q1 4-4 6-5 2-9-1l-5-5q-1.5-2 .5-2.8 1.2-.5 5 1.8Z
list.bullet.rectangle.portrait.fill	M6 1h12q3 0 3 3v16q0 3-3 3H6q-3 0-3-3V4q0-3 3-3ZM6 6v2h2V6ZM10 6v2h8V6ZM6 11v2h2v-2ZM10 11v2h8v-2ZM6 16v2h2v-2ZM10 16v2h8v-2Z
moon.stars.fill	M10 1a11 11 0 1 0 13 14A10 10 0 0 1 10 1ZM18 1l1 3 3 1-3 1-1 3-1-3-3-1 3-1ZM13 7l.8 2.2L16 10l-2.2.8L13 13l-.8-2.2L10 10l2.2-.8Z
paperplane.fill	M2 10 21 1q2-1 2 1l-7 20q-.6 2-2 .4L10 15l9-10L8 13l-6-1q-2-1 0-2Z
rectangle.grid.2x2.fill	M3 3h6q2 0 2 2v4q0 2-2 2H3q-2 0-2-2V5q0-2 2-2ZM15 3h6q2 0 2 2v4q0 2-2 2h-6q-2 0-2-2V5q0-2 2-2ZM3 13h6q2 0 2 2v4q0 2-2 2H3q-2 0-2-2v-4q0-2 2-2ZM15 13h6q2 0 2 2v4q0 2-2 2h-6q-2 0-2-2v-4q0-2 2-2Z
rectangle.portrait.and.arrow.right.fill	M4 1h9q2 0 2 2v6h-5a3 3 0 0 0 0 6h5v6q0 2-2 2H4q-2 0-2-2V3q0-2 2-2ZM9 11h10l-3-3 1.5-1.5L23 12l-5.5 5.5L16 16l3-3H9Z
rectangle.split.2x1.fill	M4 3h7v18H4q-3 0-3-3V6q0-3 3-3ZM13 3h7q3 0 3 3v12q0 3-3 3h-7Z
rectangle.split.3x1.fill	M3 3h4v18H3q-2 0-2-2V5q0-2 2-2ZM9 3h6v18H9ZM17 3h4q2 0 2 2v14q0 2-2 2h-4Z
shippingbox.fill	M2 6l4-2 10 5-4 2ZM8 3l4-2 10 5-4 2ZM1 7.5l10 5V23L2 18.5q-1-.5-1-2ZM13 12.5l10-5v9q0 1.5-1 2L13 23Z
sparkles.rectangle.stack.fill	M7 1h10q2 0 2 2H5q0-2 2-2ZM5 4.5h14q2 0 2 2H3q0-2 2-2ZM4 8h16q3 0 3 3v9q0 3-3 3H4q-3 0-3-3v-9q0-3 3-3ZM14 9l-1.3 4.6L8 15l4.7 1.4L14 21l1.3-4.6L20 15l-4.7-1.4ZM7 15l-.8 2.5L4 18.5l2.2.8L7 22l.8-2.7 2.2-.8-2.2-1Z
square.grid.3x2.fill	M2 4h4q1 0 1 1v5q0 1-1 1H2q-1 0-1-1V5q0-1 1-1ZM10 4h4q1 0 1 1v5q0 1-1 1h-4q-1 0-1-1V5q0-1 1-1ZM18 4h4q1 0 1 1v5q0 1-1 1h-4q-1 0-1-1V5q0-1 1-1ZM2 13h4q1 0 1 1v5q0 1-1 1H2q-1 0-1-1v-5q0-1 1-1ZM10 13h4q1 0 1 1v5q0 1-1 1h-4q-1 0-1-1v-5q0-1 1-1ZM18 13h4q1 0 1 1v5q0 1-1 1h-4q-1 0-1-1v-5q0-1 1-1Z
square.stack.3d.forward.dottedline.fill	M15 1q1-1 2 0l6 11-6 11q-1 1-2 0L9 12ZM9 1h2.5l-6 11 6 11H9L3 12ZM5 1h2L5 5H3ZM2 7h2l-2 4H0ZM0 13h2l2 4H2ZM3 19h2l2 4H5Z
square.stack.3d.up.fill	M1 7 12 1l11 6-11 6ZM1 12l3-1.6 8 4.5 8-4.5 3 1.6-11 6ZM1 17l3-1.6 8 4.5 8-4.5 3 1.6-11 6Z
square.stack.fill	M7 1h10q2 0 2 2H5q0-2 2-2ZM5 4.5h14q2 0 2 2H3q0-2 2-2ZM5 8h14q3 0 3 3v9q0 3-3 3H5q-3 0-3-3v-9q0-3 3-3Z
sun.max.fill	M18 12a6 6 0 1 1-12 0 6 6 0 1 1 12 0ZM11 0h2v4h-2ZM11 20h2v4h-2ZM0 11h4v2H0ZM20 11h4v2h-4ZM3 4.5 4.5 3l3 3L6 7.5ZM16.5 18l1.5-1.5 3 3-1.5 1.5ZM3 19.5l3-3 1.5 1.5-3 3ZM16.5 6l3-3L21 4.5l-3 3Z
tag.fill	M4 2h7q1 0 2 1l9 9q2 2 0 4l-6 6q-2 2-4 0l-9-9q-1-1-1-2V4q0-2 2-2ZM9 7a2 2 0 1 0-4 0 2 2 0 1 0 4 0Z


"""
