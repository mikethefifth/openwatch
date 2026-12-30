import Foundation
import WatchConnectivity

/// What the phone sends back to the Watch over WatchConnectivity: the
/// snapshot, plus the phone's own resolved server config so the Watch learns
/// whichever address actually works (for example a remote tunnel URL while
/// away from home). The config is the same one the Watch already stores in
/// its Keychain; it never leaves the encrypted WatchConnectivity channel.
struct RelayedSnapshot: Sendable {
  var snapshot: WatchSnapshot
  var config: Data?
}

/// Asks the paired iPhone for a snapshot over WatchConnectivity. The Watch
/// keeps its direct client for the moment the phone is away or does not answer.
@MainActor
final class PhoneRelay {
  static let shared = PhoneRelay()

  var isReachable: Bool { watchSessionReachable() }

  /// Deliberately **not** main-actor isolated. WatchConnectivity invokes the
  /// message callbacks on its own utility operation queue; a closure written
  /// inside a main-actor method inherits that isolation, and Swift 6 then
  /// asserts the executor in the runtime and traps with EXC_BREAKPOINT
  /// (dispatch_assert_queue_fail) the moment the phone replies.
  nonisolated func snapshot() async -> RelayedSnapshot? {
    guard watchSessionReachable() else { return nil }
    let session = WCSession.default
    return await withCheckedContinuation { continuation in
      let box = SnapshotReply(continuation)
      session.sendMessage(["request": "snapshot"], replyHandler: { reply in
        guard let data = reply["snapshot"] as? Data,
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data) else {
          box.finish(nil)
          return
        }
        box.finish(RelayedSnapshot(snapshot: snapshot, config: reply["config"] as? Data))
      }, errorHandler: { _ in
        box.finish(nil)
      })
      // The phone may have to make several server round trips over cellular
      // before it can answer; give it enough time rather than dropping to a
      // direct path that may not have a route.
      DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
        box.finish(nil)
      }
    }
  }
}

private func watchSessionReachable() -> Bool {
  WCSession.isSupported()
    && WCSession.default.activationState == .activated
    && WCSession.default.isReachable
}

private final class SnapshotReply: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false
  private let continuation: CheckedContinuation<RelayedSnapshot?, Never>

  init(_ continuation: CheckedContinuation<RelayedSnapshot?, Never>) {
    self.continuation = continuation
  }

  func finish(_ value: RelayedSnapshot?) {
    lock.lock()
    if done {
      lock.unlock()
      return
    }
    done = true
    lock.unlock()
    continuation.resume(returning: value)
  }
}
