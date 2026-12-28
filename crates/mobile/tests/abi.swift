// Host-side Swift smoke test. Keep each buffer borrowed only for the
// synchronous call. This fixture runs off-device and requires no UIKit.
import OnAgentsMobile

func exercise(_ directory: [UInt8]) {
    let sync: [UInt8] = [8, 3]
    let stop: [UInt8] = [8, 3, 18, 1, 115, 24, 12]
    var reply = [UInt8](repeating: 0, count: Int(OA_MOBILE_MAX_REPLY))

    func enter() -> Int64 {
        let owner = directory.withUnsafeBufferPointer {
            oa_mobile_v1_enter($0.baseAddress, $0.count)
        }
        precondition(owner > 0)
        return owner
    }

    func exchange(_ owner: Int64, _ command: [UInt8]) -> Int32 {
        command.withUnsafeBufferPointer { body in
            reply.withUnsafeMutableBufferPointer { buffer in
                oa_mobile_v1_exchange(
                    owner, body.baseAddress, body.count, buffer.baseAddress, buffer.count
                )
            }
        }
    }

    let first = enter()
    let size = exchange(first, sync)
    precondition(size > 4 && reply.starts(with: [8, 3]))
    let initial = Array(reply.prefix(Int(size)))
    let second = enter()
    precondition(oa_mobile_v1_leave(first) == OA_MOBILE_INACTIVE)
    precondition(exchange(first, stop) == OA_MOBILE_INACTIVE)
    precondition(exchange(second, stop) == 4 && reply.starts(with: [8, 3, 32, 1]))
    precondition(oa_mobile_v1_leave(second) == 0)
    let third = enter()
    precondition(exchange(third, sync) == OA_MOBILE_STOPPED)
    precondition(oa_mobile_v1_restart(third) == 0)
    precondition(exchange(third, sync) == size && reply.starts(with: initial))
    precondition(oa_mobile_v1_leave(third) == 0)
    print("PASS  Swift import, ownership, explicit restart and SQLite recovery")
}

exercise(Array(CommandLine.arguments[1].utf8))
