import AppKit
import Foundation
import LumenBarCore
import LumenBarUI

// Renders the interface from staged displays, to look at it and for the documentation
// (scripts/docs-figures.py puts the documentation's pictures together):
//
//     swift run pwelumenshots docs/images          welcome-light.png and welcome-dark.png
//     swift run pwelumenshots --ui <folder>        every surface, both languages, light and dark
//
// A development tool; it is not part of the app. It never touches a real display or a setting.

let arguments = Array(CommandLine.arguments.dropFirst())
let everything = arguments.first == "--ui"
let folder = everything ? arguments.dropFirst().first : arguments.first
Shots.stagedVersion = ProcessInfo.processInfo.environment["PWELUMEN_SHOTS_VERSION"]
let out = URL(fileURLWithPath: folder ?? "docs/images")

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    do {
        if everything {
            let only = Set(arguments.dropFirst(2))
            for surface in Shots.Surface.allCases where only.isEmpty || only.contains(surface.rawValue) {
                for language in [Language.chinese, .english] {
                    for dark in [false, true] {
                        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                        let name = "\(surface.rawValue)-\(language.rawValue)-\(dark ? "dark" : "light").png"
                        try Shots.render(surface, to: out.appendingPathComponent(name), dark: dark, language: language)
                    }
                }
            }
            print("wrote every surface to \(out.path)")
            exit(0)
        }
        for (name, dark) in [("welcome-light.png", false), ("welcome-dark.png", true)] {
            app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try Shots.renderWelcome(to: out.appendingPathComponent(name), dark: dark)
        }
        print("wrote welcome-light.png and welcome-dark.png to \(out.path)")
    } catch {
        FileHandle.standardError.write("failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}
