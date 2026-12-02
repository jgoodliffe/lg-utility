import LGUtilityCore
import SwiftUI

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--status") {
            StatusCommand.run()
            return
        }
        LGUtilityApp.main()
    }
}

struct LGUtilityApp: App {
    @StateObject private var controller = DisplayController()

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(controller)
        } label: {
            Image(systemName: controller.connected ? "sun.max" : "sun.max.trianglebadge.exclamationmark")
        }
        .menuBarExtraStyle(.window)
    }
}

/// `LGUtility --status`: prints what the monitor reports. Read-only.
enum StatusCommand {
    static func run() {
        let link = LGMonitorLink()
        link.start()
        let deadline = Date().addingTimeInterval(3)
        while !link.isConnected, Date() < deadline { usleep(50_000) }
        guard link.isConnected else {
            print("LG monitor control device not found")
            exit(1)
        }
        for (name, code) in [("brightness", VCP.brightness), ("contrast", VCP.contrast), ("volume", VCP.volume)] {
            if let value = link.getBlocking(code) {
                print("\(name): \(value.current) / \(value.maximum)")
            } else {
                print("\(name): no reply")
            }
        }
        if let reference = ReferenceDisplay.read() {
            print("reference display: \(reference.name) at \(Int((reference.brightness * 100).rounded()))%")
        } else {
            print("reference display: none")
        }
        // The link is meant to live as long as the process (an activated HID manager
        // must not simply be released), so leave it alive and exit here.
        exit(0)
    }
}
