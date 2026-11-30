import SwiftUI

struct ChatView: View {
    @Bindable var model: ChatViewModel
    @Environment(AppSettings.self) private var settings
    @State private var showSettings = false
    @FocusState private var inputFocused: Bool

    private let suggestions = [
        "What's the weather in Pune?",
        "Explain server-sent events in one sentence.",
        "Compare the weather in Mumbai and Delhi.",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                messages
                Divider()
                inputBar
            }
            .navigationTitle("ChatDemo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", systemImage: "trash") { model.clear() }
                        .disabled(model.items.isEmpty)
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("ChatDemo").font(.headline)
                        Text(settings.provider == .mock ? "Mock · offline" : "Groq · \(settings.model)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if model.items.isEmpty {
                        emptyState
                    }
                    ForEach(model.items) { item in
                        ChatRow(item: item).id(item.id)
                    }
                    if model.isThinking {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Thinking…").foregroundStyle(.secondary)
                        }
                        .font(.footnote)
                        .padding(.leading, 14)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .id(model.conversationID)
            .onChange(of: model.items) {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: model.isThinking) {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask anything")
                .font(.title2.weight(.semibold))
            Text("Answers stream in live through SwiftLLMKit. Ask about the weather to watch a tool call.")
                .foregroundStyle(.secondary)
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    model.send(suggestion)
                } label: {
                    Label(suggestion, systemImage: "sparkles")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.top, 40)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $model.input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .onSubmit { model.send() }
                .submitLabel(.send)

            if model.isStreaming {
                Button("Stop", systemImage: "stop.circle.fill") { model.stop() }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .tint(.red)
            } else {
                Button("Send", systemImage: "arrow.up.circle.fill") { model.send() }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .disabled(model.input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

struct ChatRow: View {
    let item: ChatItem

    var body: some View {
        switch item.kind {
        case .user(let text):
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor, in: .rect(cornerRadius: 18))
                    .foregroundStyle(.white)
            }

        case .assistant(let text, let isStreaming, let footer):
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(Self.markdown(text))
                    if isStreaming {
                        Text("▍").foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 18))
                .textSelection(.enabled)

                if let footer {
                    Text(footer)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 32)

        case .tool(let name, let arguments, let result):
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text("\(name)(\(arguments))").font(.caption.monospaced())
                } icon: {
                    if result == nil {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "wrench.and.screwdriver")
                    }
                }
                if let result {
                    Text("→ \(result)").font(.caption)
                }
            }
            .foregroundStyle(.secondary)
            .padding(10)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

        case .notice(let text, let isError):
            Label(text, systemImage: isError ? "exclamationmark.triangle" : "stop.circle")
                .font(.footnote)
                .foregroundStyle(isError ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    /// Models answer in Markdown; render bold, italics, code and links inline.
    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

#Preview {
    let settings = AppSettings()
    settings.provider = .mock
    return ChatView(model: ChatViewModel(settings: settings))
        .environment(settings)
}
