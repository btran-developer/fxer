import FXCore
import SwiftUI

/// Which agent ⌃⌘A starts, and one's own.
struct AgentSettings: View {
    @State private var found = Agents.shared.found
    @State private var choice = Agents.shared.choice
    @State private var isLooking = Agents.shared.isLooking
    @State private var own = Settings.ownAgents
    @State private var isAdding = false
    @State private var name = ""
    @State private var line = ""
    @State private var problem: String?

    /// Rows of a form, so that it lines up with the editor and the terminal.
    var body: some View {
        ChoicePicker(title: "Agent  ⌃⌘A", choice: choice, isLooking: isLooking) { Settings.agent = $0; choice = Agents.shared.choice }
        .onAppear { Agents.shared.refresh(askingShell: true) }
        .onReceive(NotificationCenter.default.publisher(for: Agents.didChange)) { _ in
            found = Agents.shared.found
            (choice, isLooking) = (Agents.shared.choice, Agents.shared.isLooking)
        }
        Text("Opens in your terminal, in the folder you are in,\nwith its usual questions before it acts.")
            .font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        ForEach(own, id: \.name) { agent in
            HStack {
                Text(agent.name)
                Text(([agent.command] + agent.arguments).joined(separator: " ")).font(Font(Theme.code(11))).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                if !found.contains(where: { $0.agent == agent }) { Text("Not found").font(.callout).foregroundStyle(Theme.quiet) }
                Button("Remove") { Agents.shared.remove(agent); own = Settings.ownAgents; choice = Agents.shared.choice }.controlSize(.small).accessibilityLabel("Remove \(agent.name)")
            }
        }
        if isAdding {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Name", text: $name, prompt: Text("Name"))
                TextField("Command", text: $line, prompt: Text("Command, as in a terminal")).font(Font(Theme.code(12))).onSubmit(add)
                if let problem { Text(problem).font(.callout).foregroundStyle(Theme.paint(Theme.red)).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    Button("Add", action: add)
                    Button("Cancel") { isAdding = false; problem = nil }
                }
            }
            .labelsHidden().textFieldStyle(.roundedBorder)
        } else {
            Button("Add Your Own…") { isAdding = true }.controlSize(.small)
        }
    }

    private func add() {
        problem = Agents.shared.add(name: name, line: line)
        guard problem == nil else { return }
        own = Settings.ownAgents
        (name, line, isAdding) = ("", "", false)
    }
}
