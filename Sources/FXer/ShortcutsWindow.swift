import AppKit
import FXCore
import SwiftUI

/// Every shortcut, read from the menus each time it opens, so it cannot be out of date.
struct ShortcutsView: View {
    struct Section: Identifiable {
        let id: String
        let rows: [(title: String, keys: String)]
    }

    let sections: [Section]

    static func current() -> [Section] {
        var order: [String] = [], rows: [String: [(String, String)]] = [:]
        for command in MenuCommands.all() where !command.keys.isEmpty {
            if rows[command.menu] == nil { order.append(command.menu) }
            rows[command.menu, default: []].append((command.title, command.keys))
        }
        return order.map { Section(id: $0, rows: rows[$0]!) }
    }

    /// Two columns of about equal length.
    private var columns: [[Section]] {
        var left: [Section] = [], right: [Section] = [], a = 0, b = 0
        for section in sections {
            if a <= b { left.append(section); a += section.rows.count + 2 } else { right.append(section); b += section.rows.count + 2 }
        }
        return [left, right]
    }

    private var signs: some View {
        HStack(spacing: 20) {
            ForEach(KeySigns.modifiers, id: \.name) { key in
                HStack(spacing: 5) {
                    Text(String(key.sign)).foregroundStyle(Theme.quiet)
                    Text(key.name)
                }
            }
        }
        .font(.callout)
        .accessibilityHidden(true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            signs
            table
        }
        .padding(28)
        .background(Color(nsColor: Theme.page))
    }

    private var table: some View {
        HStack(alignment: .top, spacing: 36) {
            ForEach(columns.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(columns[index]) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.id).font(Font(Theme.title(14)))
                            ForEach(section.rows, id: \.title) { row in
                                HStack {
                                    Text(row.title).lineLimit(1)
                                    Spacer(minLength: 16)
                                    Text(row.keys).monospacedDigit().foregroundStyle(Theme.quiet)
                                }
                                .font(.callout)
                                .contentShape(Rectangle())
                                .help(KeySigns.words(row.keys))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(row.title), \(KeySigns.words(row.keys))")
                            }
                        }
                    }
                }
                .frame(width: 270)
            }
        }
    }
}

enum ShortcutsWindow {
    private(set) static var window: NSWindow?

    /// `sections` are read before this window takes the keyboard, while the titles still speak of the files.
    static func toggle() {
        if let window, window.isVisible { return window.close() }
        let made = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        made.contentViewController = NSHostingController(rootView: ShortcutsView(sections: ShortcutsView.current()))
        made.title = "Keyboard Shortcuts"
        made.titlebarAppearsTransparent = true
        made.backgroundColor = Theme.page
        made.isReleasedWhenClosed = false
        made.tabbingMode = .disallowed
        if window == nil { made.center() }
        window = made
        made.makeKeyAndOrderFront(nil)
    }
}
