import Foundation
import OnAgentsMobile

enum HarnessFailure: String, Error {
  case inactive, stopped, invalid, storage, unavailable

  init(_ code: Int32) {
    switch code {
    case Int32(OA_MOBILE_INACTIVE): self = .inactive
    case Int32(OA_MOBILE_STOPPED): self = .stopped
    case Int32(OA_MOBILE_INVALID): self = .invalid
    case Int32(OA_MOBILE_STORAGE): self = .storage
    default: self = .unavailable
    }
  }
}

enum HarnessAction: Sendable {
  case exchange(Data)
  case restart
}

// This object is used exclusively on one serial queue. In particular, a
// leave cannot run between the size check and the one call to exchange.
private final class Writer: @unchecked Sendable {
  private let directory: @Sendable () throws -> URL
  private var owner: Int64 = 0

  init(directory: @escaping @Sendable () throws -> URL) {
    self.directory = directory
  }

  private func withName<T>(_ name: String?, _ call: (UnsafePointer<UInt8>?, Int) -> T) -> T {
    guard let name, !name.isEmpty, name.utf8.count <= OA_MOBILE_MAX_DEVICE_NAME,
      !name.utf8.contains(0)
    else { return call(nil, 0) }
    return Array(name.utf8).withUnsafeBufferPointer { call($0.baseAddress, $0.count) }
  }

  func enter(_ name: String?) throws {
    if owner > 0 { return }
    let bytes = Array(try directory().path.utf8)
    guard !bytes.isEmpty, bytes.count <= OA_MOBILE_MAX_PATH else {
      throw HarnessFailure.storage
    }
    let token = bytes.withUnsafeBufferPointer { path in
      withName(name) { oa_mobile_v1_enter_with_device_name(path.baseAddress, path.count, $0, $1) }
    }
    guard token > 0 else { throw HarnessFailure(Int32(clamping: token)) }
    owner = token
  }

  func leave() {
    if owner > 0 {
      _ = oa_mobile_v1_leave(owner)
      owner = 0
    }
  }

  func call(_ action: HarnessAction, name: String?) -> Result<Data?, HarnessFailure> {
    do {
      try enter(name)
      switch action {
      case .restart:
        let status = withName(name) { oa_mobile_v1_restart_with_device_name(owner, $0, $1) }
        return status == 0 ? .success(nil) : .failure(HarnessFailure(status))
      case .exchange(let data):
        guard !data.isEmpty, data.count <= OA_MOBILE_MAX_COMMAND else {
          return .failure(.invalid)
        }
        var reply = Data(count: Int(OA_MOBILE_MAX_REPLY))
        let count = data.withUnsafeBytes { (body: UnsafeRawBufferPointer) in
          reply.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            oa_mobile_v1_exchange(
              owner, body.bindMemory(to: UInt8.self).baseAddress, body.count,
              out.bindMemory(to: UInt8.self).baseAddress, out.count)
          }
        }
        guard count > 0, count <= reply.count else {
          return .failure(HarnessFailure(count))
        }
        reply.count = Int(count)
        return .success(reply)
      }
    } catch let error as HarnessFailure {
      return .failure(error)
    } catch {
      return .failure(.storage)
    }
  }
}

// The main thread can retire queued work even while Rust is finishing an
// earlier transaction. An accepted write is never retried after suspension.
private final class Visibility: @unchecked Sendable {
  private let lock = NSLock()
  private var visible = true
  let name: String?

  init(name: String?) {
    self.name = name
  }

  var active: Bool {
    lock.lock()
    defer { lock.unlock() }
    return visible
  }

  func retire() {
    lock.lock()
    visible = false
    lock.unlock()
  }
}

@MainActor
final class ForegroundHarness {
  typealias Completion = @MainActor @Sendable (Result<Data?, HarnessFailure>) -> Void
  private let queue = DispatchQueue(label: "dev.looopmax.onagents.harness", qos: .userInitiated)
  private let writer: Writer
  private let systemName: @MainActor () -> String?
  private var visibility: Visibility?
  private var pending = 0

  init(
    systemName: @escaping @MainActor () -> String? = { nil },
    directory: @escaping @Sendable () throws -> URL
  ) {
    self.systemName = systemName
    writer = Writer(directory: directory)
  }

  func enter() {
    guard visibility == nil else { return }
    let current = Visibility(name: systemName())
    visibility = current
    queue.async { [writer] in
      // A locked device can reject startup. A later command may try to open
      // the same directory, but the command itself only ever runs once.
      if current.active { try? writer.enter(current.name) }
    }
  }

  func leave(_ finished: @escaping @MainActor @Sendable () -> Void = {}) {
    visibility?.retire()
    visibility = nil
    queue.async { [writer] in
      writer.leave()
      DispatchQueue.main.async { finished() }
    }
  }

  func submit(_ action: HarnessAction, completion: @escaping Completion) {
    guard let current = visibility else { return completion(.failure(.inactive)) }
    guard pending < 16 else { return completion(.failure(.unavailable)) }
    if case .exchange(let bytes) = action,
      bytes.isEmpty || bytes.count > OA_MOBILE_MAX_COMMAND
    {
      return completion(.failure(.invalid))
    }
    // UIKit stays on the main actor. Only the immutable snapshot crosses the queue.
    let name: String?
    switch action {
    case .restart: name = systemName()
    case .exchange: name = current.name
    }
    pending += 1
    queue.async { [writer] in
      let result = current.active ? writer.call(action, name: name) : .failure(.inactive)
      DispatchQueue.main.async { [self] in
        pending -= 1
        completion(current === visibility ? result : .failure(.inactive))
      }
    }
  }
}
