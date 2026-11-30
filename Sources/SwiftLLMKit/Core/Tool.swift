/// What the model sees about a tool: its name, what it does, and the JSON schema of its input.
public struct ToolDefinition: Sendable, Equatable {
    public var name: String
    public var description: String
    /// A JSON Schema object describing the tool's input.
    public var inputSchema: JSONValue
    /// Asks the provider to make the model's arguments match the schema exactly, where supported.
    public var strict: Bool

    public init(name: String, description: String, inputSchema: JSONValue, strict: Bool = false) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
        self.strict = strict
    }
}

/// A function the model can ask your app to run.
///
/// When the model calls the tool, `LLMClient` runs your handler, sends the result back to the
/// model, and keeps streaming its answer.
///
/// ```swift
/// struct WeatherInput: Decodable, Sendable { let city: String }
///
/// let weather = Tool(
///     name: "get_weather",
///     description: "Current weather for a city.",
///     inputSchema: ["type": "object",
///                   "properties": ["city": ["type": "string"]],
///                   "required": ["city"]]
/// ) { (input: WeatherInput) in
///     "22°C and sunny in \(input.city)"
/// }
/// ```
public struct Tool: Sendable {
    public let definition: ToolDefinition
    public let handler: @Sendable (ToolCall) async throws -> String

    public var name: String { definition.name }

    /// Creates a tool whose handler receives the raw `ToolCall`.
    public init(
        name: String,
        description: String,
        inputSchema: JSONValue,
        strict: Bool = false,
        handler: @escaping @Sendable (ToolCall) async throws -> String
    ) {
        self.definition = ToolDefinition(
            name: name, description: description, inputSchema: inputSchema, strict: strict)
        self.handler = handler
    }

    /// Creates a tool whose handler receives the arguments decoded into your own type.
    public init<Input: Decodable & Sendable>(
        name: String,
        description: String,
        inputSchema: JSONValue,
        strict: Bool = false,
        handler: @escaping @Sendable (Input) async throws -> String
    ) {
        self.init(name: name, description: description, inputSchema: inputSchema, strict: strict) {
            call in
            try await handler(call.decodeArguments(as: Input.self))
        }
    }
}

/// The model asking to run a tool.
public struct ToolCall: Sendable, Equatable {
    /// Provider-assigned ID that links this call to its result.
    public var id: String
    public var name: String
    public var arguments: JSONValue

    public init(id: String, name: String, arguments: JSONValue) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }

    /// Decodes the arguments into your own `Decodable` type.
    public func decodeArguments<T: Decodable>(as type: T.Type = T.self) throws -> T {
        do {
            return try arguments.decode(as: T.self)
        } catch {
            throw LLMError.decoding("Arguments for tool '\(name)' don't match \(T.self): \(error)")
        }
    }
}

/// What your app sends back to the model after running a tool.
public struct ToolResult: Sendable, Equatable {
    public var toolCallID: String
    public var content: String
    /// `true` when the tool failed; the model sees the error text and can recover.
    public var isError: Bool

    public init(toolCallID: String, content: String, isError: Bool = false) {
        self.toolCallID = toolCallID
        self.content = content
        self.isError = isError
    }
}
