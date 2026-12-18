import SwiftUI

@main
struct RangeBarApp: App {
    @State private var store    = PositionStore()

    init() {
        // `RangeBar --snapshot`: fetch live positions, render the menu window to
        // <container tmp>/rangebar-snapshot.png and quit. Used to check the layout without clicking the menu bar.
        if CommandLine.arguments.contains("--snapshot") {
            Task { @MainActor in await Snapshot.run() }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environment(store)
        } label: {
            Image(systemName: "water.waves")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
enum Snapshot {
    static func run() async {
        let store = PositionStore()
        await store.refresh()
        let renderer = ImageRenderer(content: ContentView(scrolls: false).environment(store).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rangebar-snapshot.png")
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
            print("snapshot:", url.path, "error:", store.errorMessage ?? "none")
        } else {
            print("snapshot failed")
        }
        exit(0)
    }
}
