/// Single-line printable ASCII target width model for explicitly configured
/// `.iOS27` appearance (`SF Pro` UIKit advances).
///
/// Each table stores 95 `UInt16` per-character advances for ASCII `32...126`
/// in `1/1024 pt` units, derived from iOS 27.2 (`UICTContentSizeCategoryL`)
/// `NSString.size(withAttributes:)` measurements of each character repeated
/// 8 times, averaged, and rounded to the nearest `1/1024 pt` (`ascii.json`).
///
/// Widths are summed directly without pairwise kerning or ligatures; across
/// 8 held-out English phrases on all 4 covered faces (`15/17 pt`, `.regular` /
/// `.medium`), max error is `<= 1.0 pt` (longer kerning-heavy prose can drift
/// by ~0.4%). Active only when `.iOS27` is explicitly configured; returns `nil`
/// for unconfigured environments, `.macOS27`, empty/multiline/non-ASCII text,
/// custom/non-default/italic fonts, and uncovered sizes or weights.
package enum MobileTextAdvances {
  private static let firstASCII: UInt8 = 32
  private static let lastASCII: UInt8 = 126
  private static let unitsPerPoint = 1024.0

  // 95 entries covering ASCII 32 (' ') through 126 ('~'), in 1/1024 pt.
  private static let regular15: [UInt16] = [
    4080, 4538, 7095, 9435, 9435, 13972, 10688, 4320, 5625, 5625,
    7005, 9435, 4320, 7005, 4320, 4440, 9435, 6885, 9030, 9390,
    9645, 9255, 9540, 8768, 9570, 9540, 4320, 4320, 9435, 9435,
    9435, 7635, 13860, 10110, 9855, 10755, 10920, 8910, 8550, 11228,
    11160, 3870, 8025, 9878, 8482, 13185, 11160, 11610, 9518, 11610,
    9795, 9548, 9495, 11085, 10110, 14625, 10185, 9825, 9922, 5111,
    4440, 5111, 9435, 8198, 7440, 8235, 9195, 8355, 9195, 8535,
    5318, 9120, 8798, 3555, 3548, 8100, 3645, 13125, 8722, 8835,
    9135, 9120, 5741, 7669, 5340, 8722, 8085, 11655, 7815, 8100,
    8040, 5625, 3735, 5625, 9435,
  ]

  private static let medium15: [UInt16] = [
    3948, 4792, 7609, 9669, 9669, 14594, 10873, 4606, 5889, 5889,
    7077, 9669, 4606, 7077, 4606, 4608, 9743, 7155, 9253, 9627,
    9890, 9509, 9804, 8966, 9881, 9804, 4606, 4606, 9669, 9669,
    9669, 7885, 13911, 10440, 10059, 10898, 11037, 9057, 8692, 11305,
    11391, 4156, 8380, 10162, 8634, 13368, 11306, 11694, 9733, 11694,
    10026, 9761, 9644, 11214, 10377, 14859, 10471, 10122, 10001, 5232,
    4608, 5232, 9669, 8444, 7440, 8448, 9404, 8512, 9404, 8701,
    5601, 9322, 9044, 3781, 3774, 8429, 3882, 13474, 8969, 8997,
    9341, 9335, 6022, 7911, 5642, 8969, 8315, 12065, 8131, 8405,
    8194, 5889, 3963, 5889, 9669,
  ]

  private static let regular17: [UInt16] = [
    4454, 4972, 7871, 10523, 10523, 15666, 11942, 4726, 6205, 6205,
    7769, 10523, 4726, 7769, 4726, 4862, 10523, 7633, 10064, 10472,
    10761, 10319, 10642, 9766, 10676, 10642, 4726, 4726, 10523, 10523,
    10523, 8483, 15538, 11288, 10999, 12019, 12206, 9928, 9520, 12554,
    12478, 4216, 8925, 11024, 9444, 14773, 12478, 12988, 10616, 12988,
    10931, 10650, 10591, 12393, 11288, 16405, 11373, 10965, 11076, 5784,
    4862, 5784, 10523, 9120, 8262, 9163, 10251, 9299, 10251, 9503,
    5856, 10166, 9800, 3859, 3850, 9010, 3961, 14705, 9716, 9843,
    10183, 10166, 6337, 8521, 5882, 9716, 8993, 13039, 8687, 9010,
    8942, 6205, 4063, 6205, 10523,
  ]

  private static let medium17: [UInt16] = [
    4304, 5261, 8454, 10788, 10788, 16370, 12153, 5050, 6504, 6504,
    7850, 10788, 5050, 7850, 5050, 5052, 10872, 7938, 10316, 10740,
    11038, 10607, 10941, 9991, 11028, 10941, 5050, 5050, 10788, 10788,
    10788, 8767, 15596, 11662, 11230, 12181, 12338, 10095, 9681, 12642,
    12740, 4540, 9327, 11347, 9615, 14980, 12643, 13083, 10861, 13083,
    11193, 10892, 10759, 12539, 11590, 16670, 11697, 11302, 11164, 5921,
    5052, 5921, 10788, 9399, 8262, 9405, 10488, 9477, 10488, 9692,
    6178, 10395, 10079, 4115, 4108, 9382, 4229, 15101, 9994, 10027,
    10417, 10409, 6655, 8796, 6224, 9994, 9253, 13503, 9045, 9356,
    9117, 6504, 4322, 6504, 10788,
  ]

  private static func advanceTable(for font: Font) -> [UInt16]? {
    guard font.family == Font.body.family, !font.isItalic,
      let pointSize = Int(exactly: Double(font.size))
    else { return nil }
    switch (pointSize, font.weight) {
    case (15, .regular): return regular15
    case (15, .medium): return medium15
    case (17, .regular): return regular17
    case (17, .medium): return medium17
    default: return nil
    }
  }

  /// Returns `true` when `text` and `font` are eligible for the iOS 27 Latin
  /// target-width model under the current ambient `EnvironmentValues`.
  package static func supports(_ text: String, font: Font) -> Bool {
    supports(text, font: font, environment: EnvironmentValues.current)
  }

  /// Returns `true` when `text` and `font` are eligible for the iOS 27 Latin
  /// target-width model under `environment`.
  package static func supports(
    _ text: String,
    font: Font,
    environment: EnvironmentValues
  ) -> Bool {
    guard environment.usesConfiguredIOS27Appearance,
      !text.isEmpty,
      advanceTable(for: font) != nil
    else { return false }
    return text.utf8.allSatisfy { $0 >= firstASCII && $0 <= lastASCII }
  }

  /// Estimates the iOS 27.2 UIKit single-line width in points for printable
  /// ASCII `text` in `font` when `.iOS27` appearance is explicitly active in
  /// `EnvironmentValues.current`. Returns `nil` when ineligible.
  package static func referenceWidth(_ text: String, font: Font) -> Double? {
    referenceWidth(text, font: font, environment: EnvironmentValues.current)
  }

  /// Estimates the iOS 27.2 UIKit single-line width in points for printable
  /// ASCII `text` in `font` under an explicit `environment`. Returns `nil`
  /// when `.iOS27` is not explicitly configured or the input is ineligible.
  package static func referenceWidth(
    _ text: String,
    font: Font,
    environment: EnvironmentValues
  ) -> Double? {
    guard environment.usesConfiguredIOS27Appearance,
      !text.isEmpty,
      let table = advanceTable(for: font)
    else { return nil }
    var totalUnits: UInt64 = 0
    for byte in text.utf8 {
      guard byte >= firstASCII && byte <= lastASCII else { return nil }
      totalUnits += UInt64(table[Int(byte - firstASCII)])
    }
    let width = Double(totalUnits) / unitsPerPoint
    return width.isFinite && width > 0 ? width : nil
  }
}
