import Foundation

/// Messages-API (platform.claude.com/docs). Für Swift gibt es kein offizielles SDK, deshalb direkt über HTTP.
enum Claude {
    private struct Request: Encodable {
        struct Message: Encodable { var role = "user", content: String }
        struct Config: Encodable {
            struct Format: Encodable {
                struct Schema: Encodable {
                    var type = "object"
                    var properties = ["svg": ["type": "string"]]
                    var required = ["svg"]
                    var additionalProperties = false
                }
                var type = "json_schema", schema = Schema()
            }
            /// Ausdrücklich gesetzt. Im Vergleich mit `low` messen, sobald ein Schlüssel vorliegt.
            var effort = "medium", format = Format()
        }
        var model = SmartService.claude.model
        var max_tokens = SmartService.maxOutputTokens
        var system: String
        var messages: [Message]
        var output_config = Config()
    }

    static func body(_ prompt: IconPrompt) throws -> Data {
        try jsonBody(Request(system: prompt.system, messages: [.init(content: prompt.user)]))
    }

    static func reply(from data: Data) throws -> (reply: IconReply, cost: Int) {
        struct Response: Decodable {
            struct Block: Decodable { var type: String, text: String? }
            struct Usage: Decodable { var input_tokens: Int, output_tokens: Int }
            var stop_reason: String?
            var content: [Block]
            var usage: Usage
        }
        struct Drawing: Decodable { var svg: String }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw SmartFailure.unreadable }
        let cost = SmartService.claude.cost(input: response.usage.input_tokens, output: response.usage.output_tokens)
        switch response.stop_reason {
        case "refusal": return (.refused, cost)
        case "max_tokens": return (.cutOff, cost)
        case "end_turn":
            // Davor können Denkblöcke stehen.
            let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
            guard let drawing = try? JSONDecoder().decode(Drawing.self, from: Data(text.utf8)) else { throw SmartFailure.unreadable }
            return (.svg(drawing.svg), cost)
        default: throw SmartFailure.unreadable
        }
    }
}
