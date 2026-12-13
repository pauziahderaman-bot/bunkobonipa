import SwiftUI

struct RootView: View {
    @EnvironmentObject var library: LibraryStore

    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
            BrowseRootView()
                .tabItem { Label("Browse", systemImage: "globe") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .fullScreenCover(item: $library.openBook) { book in
            ReaderView(book: book, rootDir: library.dir(for: book))
                .environmentObject(library)
        }
        .onOpenURL { url in
            Task { await library.importExternal(url) }
        }
        .alert("Library", isPresented: Binding(
            get: { library.message != nil },
            set: { if !$0 { library.message = nil } }
        ), actions: {
            Button("OK", role: .cancel) {}
        }, message: {
            Text(library.message ?? "")
        })
    }
}
