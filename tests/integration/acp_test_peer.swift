// A deterministic, text-only peer built into a temporary directory solely for
// the macOS integration test. No model access, user credentials or real tools.
import Foundation

typealias Object = [String: Any]
func emit(_ body: Object) throws {
    var message = body
    message["jsonrpc"] = "2.0"
    var data = try JSONSerialization.data(withJSONObject: message)
    data.append(10)
    FileHandle.standardOutput.write(data)
}

var turns = 0
while let line = readLine() {
    guard let request = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? Object,
          let method = request["method"] as? String, let id = request["id"],
          let params = request["params"] as? Object else { continue }
    switch method {
    case "initialize":
        if params["protocolVersion"] as? Int != 1 {
            try emit(["id": id, "error": ["code": -32602, "message": "unsupported"]])
            continue
        }
        try emit(["id": id, "result": ["protocolVersion": 1, "agentCapabilities": Object(),
              "agentInfo": ["name": "integration-peer", "version": "1.2.3"]]])
    case "session/new":
        turns = 0
        try emit(["id": id, "result": ["sessionId": "temporary-turns"]])
    case "session/prompt":
        turns += 1
        let text = (params["prompt"] as? [Object])?.first?["text"] as? String ?? ""
        let output = text.contains("private-marker") ? "history-leaked" : "ACP #\(turns)"
        let update: Object = ["sessionUpdate": "agent_message_chunk",
                              "content": ["type": "text", "text": output]]
        try emit(["method": "session/update", "params": ["sessionId": "temporary-turns", "update": update]])
        try emit(["id": id, "result": ["stopReason": "end_turn"]])
    default:
        try emit(["id": id, "error": ["code": -32601, "message": "unsupported"]])
    }
}
