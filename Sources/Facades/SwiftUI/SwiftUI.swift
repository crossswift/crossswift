// The user-facing compatibility module.
//
// Unofficial; not affiliated with Apple.

@_exported import Combine
#if CROSS_SWIFTUI_ESSENTIALS
  @_exported import FoundationEssentials
#else
  @_exported import Foundation
#endif
@_exported import CrossSwiftUIRuntime
@_exported import CrossSwiftUI
#if os(WASI)
  public typealias URLSession = CrossSwiftUI.WebURLSession
  public typealias URLResponse = CrossSwiftUI.WebURLResponse
  public typealias DispatchQueue = CrossSwiftUI.WebDispatchQueue
  public typealias DispatchTime = CrossSwiftUI.WebDispatchTime
  public typealias DispatchTimeInterval = CrossSwiftUI.WebDispatchTimeInterval
  public typealias Timer = CrossSwiftUI.WebTimer
  public typealias RunLoop = CrossSwiftUI.WebRunLoop
#elseif os(Android)
  // Android backend is re-exported via `CrossSwiftUI` above.
#elseif CROSS_SWIFTUI_HARMONY
  #if CROSS_SWIFTUI_HARMONY_DESKTOP
    @_exported import CrossAppKit
    @_exported import CrossUIKit
    @_exported import CrossFoundation
    @_exported import CoreGraphics

    extension CrossSwiftUIRuntime.Path {
      public var cgPath: CGPath { CGPath(commands: self.commands) }
    }
  #endif
#else
  #if !os(macOS) && !CROSS_SWIFTUI_ESSENTIALS
    @_exported import CrossAppKit
    @_exported import CrossUIKit
    @_exported import CrossFoundation
    @_exported import CoreGraphics
    import UniformTypeIdentifiers

    extension CrossSwiftUIRuntime.Path {
      public var cgPath: CGPath { CGPath(commands: self.commands) }
    }

    extension CrossSwiftUIRuntime.View {
      public func fileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [UTType],
        allowsMultipleSelection: Bool = false,
        onCompletion: @escaping (Result<[URL], any Error>) -> Void
      ) -> some View {
        fileImporter(
          isPresented: isPresented,
          allowedContentTypes: allowedContentTypes.compactMap(\.preferredFilenameExtension),
          allowsMultipleSelection: allowsMultipleSelection,
          onCompletion: onCompletion
        )
      }

      public func fileImporter(
        isPresented: Binding<Bool>,
        allowedContentTypes: [UTType],
        onCompletion: @escaping (Result<URL, any Error>) -> Void
      ) -> some View {
        fileImporter(
          isPresented: isPresented,
          allowedContentTypes: allowedContentTypes.compactMap(\.preferredFilenameExtension),
          onCompletion: onCompletion
        )
      }
    }
  #endif
#endif
