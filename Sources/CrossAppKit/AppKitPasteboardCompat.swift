#if os(macOS)
  import AppKit

  public typealias _CrossAppKitApplePasteboardType = AppKit.NSPasteboard.PasteboardType

  internal func _crossAppKitAttributedString(
    pasteboardPropertyList propertyList: Any,
    ofType type: _CrossAppKitApplePasteboardType
  ) -> Foundation.NSAttributedString? {
    Foundation.NSAttributedString(pasteboardPropertyList: propertyList, ofType: type)
  }
#endif
