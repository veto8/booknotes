import SwiftUI

@main
struct BooknotesApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var library = Result { try LibraryModel() }

    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let model):
                RootView(model: model)
                    .onOpenURL { model.open($0) }
                    .onChange(of: phase, initial: true) { _, phase in
                        if phase == .active { model.startPeer() }
                        if phase == .background { model.stopPeer() }
                    }
            case .failure(let error):
                Text(error.localizedDescription).padding(32)
            }
        }
    }
}
