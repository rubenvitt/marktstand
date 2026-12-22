import Foundation

/// Messages-API (platform.claude.com/docs). Für Swift gibt es kein offizielles SDK, deshalb direkt über HTTP.
enum Claude {
    /// Feld der Antwort, immer Text.
    struct Property: Encodable {
        var type = "string"
        var `enum`: [String]?
        init(oneOf values: [String]? = nil) { `enum` = values }
    }

    enum Reply<Value> { case value(Value), refused, cutOff }

    private struct Request: Encodable {
        struct Message: Encodable { var role = "user", content: String }
        struct Config: Encodable {
            struct Format: Encodable {
                struct Schema: Encodable {
                    var type = "object"
                    var properties: [String: Property]
                    var required: [String]
                    var additionalProperties = false
                }
                var type = "json_schema", schema: Schema
            }
            /// Ausdrücklich gesetzt. Im Vergleich mit `low` messen, sobald ein Schlüssel vorliegt.
            var effort = "medium", format: Format
        }
        var model = SmartService.claude.model
        var max_tokens = SmartService.maxOutputTokens
        var system: String
        var messages: [Message]
        var output_config: Config
    }

    private struct Response: Decodable {
        struct Block: Decodable { var type: String, text: String? }
        struct Usage: Decodable { var input_tokens: Int, output_tokens: Int }
        var stop_reason: String?
        var content: [Block]
        var usage: Usage
    }

    static func body(_ prompt: IconPrompt) throws -> Data {
        try body(system: prompt.system, user: prompt.user, properties: ["svg": Property()])
    }

    static func body(system: String, user: String, properties: [String: Property]) throws -> Data {
        try jsonBody(Request(
            system: system, messages: [.init(content: user)],
            output_config: .init(format: .init(schema: .init(properties: properties, required: properties.keys.sorted())))))
    }

    static func reply(from data: Data) throws -> (reply: IconReply, cost: Int) {
        struct Drawing: Decodable { var svg: String }
        let (reply, cost) = try answer(from: data, as: Drawing.self)
        return switch reply {
        case .value(let drawing): (.svg(drawing.svg), cost)
        case .refused: (.refused, cost)
        case .cutOff: (.cutOff, cost)
        }
    }

    static func answer<Value: Decodable>(from data: Data, as type: Value.Type) throws -> (reply: Reply<Value>, cost: Int) {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw SmartFailure.unreadable }
        let cost = SmartService.claude.cost(input: response.usage.input_tokens, output: response.usage.output_tokens)
        switch response.stop_reason {
        case "refusal": return (.refused, cost)
        case "max_tokens": return (.cutOff, cost)
        case "end_turn":
            // Davor können Denkblöcke stehen.
            let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
            guard let value = try? JSONDecoder().decode(type, from: Data(text.utf8)) else { throw SmartFailure.unreadable }
            return (.value(value), cost)
        default: throw SmartFailure.unreadable
        }
    }
}
