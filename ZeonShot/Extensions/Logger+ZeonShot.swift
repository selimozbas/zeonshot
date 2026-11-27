import Foundation
import os

extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.selimozbas.zeonshot"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let capture = Logger(subsystem: subsystem, category: "capture")
    static let editor = Logger(subsystem: subsystem, category: "editor")
    static let permissions = Logger(subsystem: subsystem, category: "permissions")
    static let hotkeys = Logger(subsystem: subsystem, category: "hotkeys")
}
