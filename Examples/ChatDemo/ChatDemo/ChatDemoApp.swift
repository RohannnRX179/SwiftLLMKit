import SwiftUI

@main
struct ChatDemoApp: App {
    @State private var settings: AppSettings
    @State private var model: ChatViewModel

    init() {
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _model = State(initialValue: ChatViewModel(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            ChatView(model: model)
                .environment(settings)
        }
    }
}
