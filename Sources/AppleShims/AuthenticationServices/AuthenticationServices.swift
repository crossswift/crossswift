import Foundation
import CrossAppKit
import NativeAPI

#if !os(macOS)
  public typealias ASPresentationAnchor = NSWindow

  @MainActor
  public protocol ASWebAuthenticationPresentationContextProviding: AnyObject {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor
  }

  @MainActor
  open class ASWebAuthenticationSession: NSObject {
    public enum Callback: Sendable {
      case customScheme(String)
      case https(host: String, path: String)
    }

    public weak var presentationContextProvider: (any ASWebAuthenticationPresentationContextProviding)?
    public var prefersEphemeralWebBrowserSession: Bool = false
    private let authURL: URL
    private let callbackScheme: String?
    private let callbackHTTPS: (host: String, path: String)?
    private let completionHandler: (URL?, (any Error)?) -> Void
    private var nativeSession: NativeAPI.WebAuthSession?
    private var hasCompleted = false

    public init(
      url: URL,
      callbackURLScheme: String?,
      completionHandler: @escaping (URL?, (any Error)?) -> Void
    ) {
      self.authURL = url
      self.callbackScheme = callbackURLScheme
      self.callbackHTTPS = nil
      self.completionHandler = completionHandler
      super.init()
    }

    public init(
      url: URL,
      callback: Callback,
      completionHandler: @escaping (URL?, (any Error)?) -> Void
    ) {
      self.authURL = url
      switch callback {
      case .customScheme(let scheme):
        self.callbackScheme = scheme
        self.callbackHTTPS = nil
      case .https(let host, let path):
        self.callbackScheme = nil
        self.callbackHTTPS = (host, path)
      }
      self.completionHandler = completionHandler
      super.init()
    }

    /// Runs the authorization through `NativeAPI.WebAuthSession`, anchored to the
    /// presentation anchor window when one is provided.
    @discardableResult
    public func start() -> Bool {
      guard !hasCompleted else { return false }
      guard
        let session = NativeAPI.WebAuthSession.create(
          authURL.absoluteString,
          callbackScheme: callbackScheme ?? "")
      else {
        finish(with: nil, error: ASWebAuthenticationSessionError(.canceledLogin))
        return false
      }
      if let target = callbackHTTPS {
        session.setCallbackHttpsTarget(target.host, path: target.path)
      }
      session.setPrefersEphemeral(prefersEphemeralWebBrowserSession)
      if let anchor = presentationContextProvider?.presentationAnchor(for: self) {
        session.setParentWindow(anchor.nativeWindow)
      }
      nativeSession = session
      let started = session.start { [weak self] result in
        MainActor.assumeIsolated {
          guard let self else { return }
          switch result.status {
          case .completed:
            let url = result.callbackUrl.flatMap(URL.init(string:))
            self.finish(with: url, error: url == nil ? ASWebAuthenticationSessionError(.canceledLogin) : nil)
          case .userCanceled:
            self.finish(with: nil, error: ASWebAuthenticationSessionError(.canceledLogin))
          case .presentationContextMissing:
            self.finish(with: nil, error: ASWebAuthenticationSessionError(.presentationContextNotProvided))
          default:
            let detail = result.errorMessage ?? "WebAuthSession failed (status \(result.status.rawValue))"
            self.finish(
              with: nil,
              error: NSError(domain: "ASWebAuthenticationSession", code: Int(result.status.rawValue), userInfo: [NSLocalizedDescriptionKey: detail])
            )
          }
        }
      }
      if !started {
        finish(with: nil, error: ASWebAuthenticationSessionError(.presentationContextInvalid))
      }
      return started
    }

    public func cancel() {
      nativeSession?.cancel()
      finish(with: nil, error: ASWebAuthenticationSessionError(.canceledLogin))
    }

    public var isActive: Bool {
      nativeSession?.isActive == true && !hasCompleted
    }

    private func finish(with url: URL?, error: (any Error)?) {
      guard !hasCompleted else { return }
      hasCompleted = true
      completionHandler(url, error)
    }
  }

  public struct ASWebAuthenticationSessionError: Error, Equatable, Hashable, Sendable {
    public enum Code: Int, Sendable {
      case canceledLogin = 1
      case presentationContextNotProvided = 2
      case presentationContextInvalid = 3
    }
    public let code: Code
    public init(_ code: Code) { self.code = code }
  }
#endif
