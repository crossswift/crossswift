import AppKit
import ApplicationServices

// Target a fresh process. Opt-in active references are kept separate.
guard CommandLine.arguments.count == 6 else { exit(64) }
let config = NSWorkspace.OpenConfiguration()
let active = ProcessInfo.processInfo.environment["GALLERY_ACTIVE"] == "1"
if active {
  guard
    CGEventSource.secondsSinceLastEventType(
      .hidSystemState, eventType: .mouseMoved) > 120,
    CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) > 120
  else {
    print("Active capture skipped because this Mac has recent input.")
    exit(75)
  }
}
config.activates = active
config.createsNewApplicationInstance = true
config.arguments = ["--page", CommandLine.arguments[3]]
let launched: NSRunningApplication = try await NSWorkspace.shared.openApplication(
  at: URL(fileURLWithPath: CommandLine.arguments[1]), configuration: config)
defer { launched.terminate() }
let pid = launched.processIdentifier
try await Task.sleep(nanoseconds: 1_000_000_000)
let folder = URL(fileURLWithPath: CommandLine.arguments[2])
let app = AXUIElementCreateApplication(pid)
func attr(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
  var result: CFTypeRef?
  guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else {
    return nil
  }
  return result
}
func frame(_ node: AXUIElement) -> CGRect? {
  guard let p = attr(node, "AXPosition"), let s = attr(node, "AXSize") else { return nil }
  var point = CGPoint.zero
  var size = CGSize.zero
  guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
    AXValueGetValue(s as! AXValue, .cgSize, &size)
  else { return nil }
  return CGRect(origin: point, size: size)
}
guard let window = (attr(app, "AXWindows") as? [AXUIElement])?.first,
  let initialBounds = frame(window),
  let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
  let entry = list.first(where: {
    ($0["kCGWindowOwnerPID"] as? Int32) == pid && ($0["kCGWindowLayer"] as? Int) == 0
      && ($0["kCGWindowBounds"] as? [String: CGFloat])?["Width"] == initialBounds.width
  }),
  let id = entry["kCGWindowNumber"] as? Int
else { throw CocoaError(.fileReadUnknown) }
var bounds = initialBounds
var darkSwitch: AXUIElement?
var buttons: [String: AXUIElement] = [:]
var nodes = [[String: Any]]()
func walk(_ element: AXUIElement) {
  var data = [String: Any]()
  for field in [
    "AXRole", "AXIdentifier", "AXTitle", "AXDescription", "AXValue", "AXEnabled", "AXSelected",
    "AXFocused",
  ] {
    let value = attr(element, field)
    if let string = value as? String, !string.isEmpty { data[field] = string }
    if let number = value as? NSNumber { data[field] = number }
  }
  if let rect = frame(element) {
    data["rect"] = [rect.minX - bounds.minX, rect.minY - bounds.minY, rect.width, rect.height]
  }
  if data["AXRole"] as? String == "AXCheckBox", nodes.last?["AXValue"] as? String == "Dark" {
    darkSwitch = element
  }
  if data["AXRole"] as? String == "AXCheckBox",
    let name = (data["AXDescription"] ?? nodes.last?["AXValue"]) as? String
  {
    buttons[name] = element
  }
  if let role = data["AXRole"] as? String, ["AXButton", "AXLink", "AXRadioButton"].contains(role),
    let title = (data["AXTitle"] ?? data["AXDescription"]) as? String
  {
    buttons[title] = element
  }
  nodes.append(data)
  for child in attr(element, "AXChildren") as? [AXUIElement] ?? [] { walk(child) }
}
func snapshot(_ scheme: String) throws {
  for _ in 0..<5 {
    nodes.removeAll()
    buttons.removeAll()
    darkSwitch = nil
    walk(window)
    if darkSwitch != nil { break }
    Thread.sleep(forTimeInterval: 0.25)
  }
  guard darkSwitch != nil else { throw CocoaError(.fileReadUnknown) }
  guard launched.isActive == active else {
    print("Window activation changed during capture.")
    throw CocoaError(.userCancelled)
  }
  let url = folder.appendingPathComponent(CommandLine.arguments[3] + "-" + scheme)
  let capture = Process()
  capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
  capture.arguments = ["-x", "-o", "-l", String(id), url.appendingPathExtension("png").path]
  try capture.run()
  capture.waitUntilExit()
  guard capture.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
  let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)!
  let info: [String: Any] = [
    "scheme": scheme, "nodes": nodes, "os": ProcessInfo.processInfo.operatingSystemVersionString,
    "active": NSRunningApplication(processIdentifier: pid)?.isActive ?? false,
    "accentRGB": [accent.redComponent, accent.greenComponent, accent.blueComponent],
  ]
  try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys]).write(
    to: url.appendingPathExtension("json"))
}
try snapshot("light")
if let driver = ProcessInfo.processInfo.environment["GALLERY_POINTER_DRIVER"] {
  // This mode uses the real pointer. The harness always releases the button
  // inside a single drag command. Never inject keys or click at static points.
  let dark = ProcessInfo.processInfo.environment["GALLERY_POINTER_DARK"] == "1"
  let checked = ProcessInfo.processInfo.environment["GALLERY_POINTER_CHECKED"] == "1"
  let track = ProcessInfo.processInfo.environment["GALLERY_POINTER_SWITCH"] == "1"
  let prefix = (dark ? "dark-" : "") + (checked ? "checked-" : (track ? "switch-" : ""))
  let page = CommandLine.arguments[3]
  guard active, ["buttons", "toggles"].contains(page) else { throw CocoaError(.userCancelled) }
  let isCheckbox = page == "toggles"
  let checkboxTitle = checked ? "Auto-save documents" : "Show line numbers"
  let target = isCheckbox ? (track ? "Dark Sidebar" : checkboxTitle) : "Automatic"
  let role = isCheckbox ? "AXCheckBox" : "AXButton"
  func feedback(_ released: Bool) -> Bool {
    if track {
      guard let element = buttons[target], attr(element, "AXRole") as? String == role else {
        return false
      }
      return (attr(element, "AXValue") as? NSNumber)?.boolValue == released
    }
    if isCheckbox {
      let matches = nodes.filter {
        $0["AXRole"] as? String == role && $0["AXDescription"] as? String == target
      }
      return matches.count == 1
        && (matches[0]["AXValue"] as? NSNumber)?.boolValue == (checked != released)
    }
    return nodes.contains(where: { $0["AXValue"] as? String == "Automatic tapped (1)" }) == released
  }
  if dark {
    guard let toggle = darkSwitch, (attr(toggle, "AXValue") as? NSNumber)?.intValue == 0,
      AXUIElementPerformAction(toggle, "AXPress" as CFString) == .success
    else { throw CocoaError(.featureUnsupported) }
    try await Task.sleep(nanoseconds: 800_000_000)
    guard (attr(toggle, "AXValue") as? NSNumber)?.intValue == 1 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try snapshot("dark")
  }
  guard
    feedback(false), let button = buttons[target], let rect = frame(button),
    attr(button, "AXRole") as? String == role, attr(button, "AXEnabled") as? Bool == true,
    !rect.isEmpty, bounds.contains(rect), !isCheckbox || rect.width > rect.height,
    let x = Int(
      exactly: (isCheckbox && !track ? rect.minX + rect.height / 2 : rect.midX).rounded()),
    let y = Int(exactly: rect.midY.rounded()), rect.contains(CGPoint(x: x, y: y))
  else { throw CocoaError(.featureUnsupported) }
  func input(_ args: [String], wait: Bool = true) throws -> Process {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: driver)
    task.arguments = args
    let pipe = Pipe()
    task.standardOutput = pipe
    try task.run()
    if wait {
      task.waitUntilExit()
      guard task.terminationStatus == 0 else { throw CocoaError(.userCancelled) }
      if args.first == "owner" {
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard
          String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            == String(pid)
        else { throw CocoaError(.userCancelled) }
      }
    }
    return task
  }
  let point = [String(x), String(y)]
  func verifyTarget() throws {
    guard launched.isActive, let cursor = CGEvent(source: nil)?.location,
      abs(cursor.x - CGFloat(x)) < 1, abs(cursor.y - CGFloat(y)) < 1,
      NSEvent.pressedMouseButtons == 0, frame(button) == rect,
      CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) > 120
    else { throw CocoaError(.userCancelled) }
    _ = try input(["owner"] + point)
  }
  _ = try input(["idle"])
  guard launched.isActive, NSEvent.pressedMouseButtons == 0,
    CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) > 120
  else { throw CocoaError(.userCancelled) }
  _ = try input(["owner"] + point)
  _ = try input(["move"] + point + ["400"])
  try await Task.sleep(nanoseconds: 400_000_000)
  try verifyTarget()
  try snapshot(prefix + "hover")
  guard feedback(false)
  else { throw CocoaError(.fileReadCorruptFile) }
  try verifyTarget()
  let press = try input(["drag"] + point, wait: false)
  do {
    defer { press.waitUntilExit() }
    try await Task.sleep(nanoseconds: 120_000_000)
    guard NSEvent.pressedMouseButtons == 1 else { throw CocoaError(.userCancelled) }
    try snapshot(prefix + "pressed")
    guard feedback(false)
    else { throw CocoaError(.fileReadCorruptFile) }
    guard NSEvent.pressedMouseButtons == 1 else { throw CocoaError(.userCancelled) }
  }
  try await Task.sleep(nanoseconds: 600_000_000)
  guard press.terminationStatus == 0, NSEvent.pressedMouseButtons == 0 else {
    throw CocoaError(.userCancelled)
  }
  try snapshot(prefix + "released")
  guard feedback(true)
  else { throw CocoaError(.fileReadCorruptFile) }
} else if ProcessInfo.processInfo.environment["GALLERY_RESIZE"] == "1" {
  for (name, target) in [
    ("compact", CGSize(width: 900, height: 640)), ("expanded", initialBounds.size),
  ] {
    var size = target
    guard let value = AXValueCreate(.cgSize, &size),
      AXUIElementSetAttributeValue(window, "AXSize" as CFString, value) == .success
    else { throw CocoaError(.featureUnsupported) }
    try await Task.sleep(nanoseconds: 800_000_000)
    guard let measured = frame(window), measured.size == target else {
      print("Resize failed", target, frame(window) as Any)
      throw CocoaError(.fileReadCorruptFile)
    }
    bounds = measured
    try snapshot(name)
  }
} else {
  guard let toggle = darkSwitch, (attr(toggle, "AXValue") as? NSNumber)?.intValue == 0,
    AXUIElementPerformAction(toggle, "AXPress" as CFString) == .success
  else {
    throw CocoaError(.featureUnsupported)
  }
  try await Task.sleep(nanoseconds: 800_000_000)
  guard (attr(toggle, "AXValue") as? NSNumber)?.intValue == 1 else {
    throw CocoaError(.fileReadCorruptFile)
  }
  try snapshot("dark")

  // AX actions exercise the real control without moving a shared pointer.
  // Record both directions so losing the second action cannot go unnoticed.
  let scenarios = try JSONDecoder().decode(
    [String: [[String]]].self,
    from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4])))
  let checksPickers = CommandLine.arguments[3] == "pickers"
  let checksToggles = CommandLine.arguments[3] == "toggles"
  if let steps = scenarios[CommandLine.arguments[3]],
    !(checksToggles || checksPickers) || CommandLine.arguments[5] == "1"
  {
    let actions = CommandLine.arguments[5] == "1" ? steps : Array(steps.prefix(3))
    let dark = ProcessInfo.processInfo.environment["GALLERY_DARK_ACTIONS"] == "1"
    if !dark {
      guard let toggle = darkSwitch,
        AXUIElementPerformAction(toggle, "AXPress" as CFString) == .success
      else { throw CocoaError(.featureUnsupported) }
      try await Task.sleep(nanoseconds: 800_000_000)
      try snapshot("restored")
      guard let off = darkSwitch, (attr(off, "AXValue") as? NSNumber)?.intValue == 0
      else { throw CocoaError(.fileReadCorruptFile) }
    }
    let prefix = dark ? "dark-" : ""
    for (i, action) in actions.enumerated() {
      guard let button = buttons[action[0]] else { throw CocoaError(.featureUnsupported) }
      let disabled = action[0] == "Disabled Off"
      guard (attr(button, "AXEnabled") as? NSNumber)?.boolValue == !disabled else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let result = AXUIElementPerformAction(button, "AXPress" as CFString)
      guard disabled || result == .success else { throw CocoaError(.featureUnsupported) }
      try await Task.sleep(nanoseconds: 500_000_000)
      try snapshot("\(prefix)action-\(i+1)")
      if checksPickers {
        guard let selected = buttons[action[0]],
          (attr(selected, "AXValue") as? NSNumber)?.boolValue == true
        else { throw CocoaError(.fileReadCorruptFile) }
      }
      if checksToggles {
        guard let control = buttons[action[0]],
          (attr(control, "AXValue") as? NSNumber)?.boolValue == (action[1] == "on")
        else { throw CocoaError(.fileReadCorruptFile) }
        continue
      }
      guard nodes.contains(where: { $0["AXValue"] as? String == action[1] }) else {
        print("Missing feedback", action[1])
        throw CocoaError(.fileReadCorruptFile)
      }
    }
  }
}
