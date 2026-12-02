import Foundation
import SwiftUI

/// Which agents are connected over MCP and what they are doing, from the control socket's events. Shown in the toolbar.
@MainActor
@Observable
final class AgentStatus {
    struct Agent: Equatable {
        let session: String
        let name: String
        let since: Date
    }

    struct Action: Equatable {
        var date: Date
        let tool: String
        let agent: String?
        var ok: Bool?
        var count: Int
    }

    private(set) var agents: [Agent] = []
    /// Tool calls running now, by call order (the socket serves one at a time, so usually zero or one).
    private(set) var working: [(tool: String, session: String?)] = []
    /// Most recent last; repeated calls of the same tool by the same agent are counted in one entry.
    private(set) var recent: [Action] = []
    static let recentLimit = 6

    func apply(_ event: ControlEvent, at date: Date = .now) {
        switch event {
        case .connected(let session, let client, _):
            agents.removeAll { $0.session == session }
            agents.append(Agent(session: session, name: Self.displayName(client: client), since: date))
        case .disconnected(let session):
            agents.removeAll { $0.session == session }
            working.removeAll { $0.session == session }
        case .began(let tool, let session):
            working.append((tool, session))
            let agent = name(of: session)
            if let last = recent.last, last.tool == tool, last.agent == agent {
                recent[recent.count - 1].date = date
                recent[recent.count - 1].count += 1
                recent[recent.count - 1].ok = nil
            } else {
                recent.append(Action(date: date, tool: tool, agent: agent, ok: nil, count: 1))
                if recent.count > Self.recentLimit { recent.removeFirst(recent.count - Self.recentLimit) }
            }
        case .ended(let tool, let session, let ok):
            if let index = working.firstIndex(where: { $0.tool == tool && $0.session == session }) { working.remove(at: index) }
            if let index = recent.lastIndex(where: { $0.tool == tool && $0.agent == name(of: session) }) { recent[index].ok = ok }
        }
    }

    var isConnected: Bool { !agents.isEmpty }
    var isWorking: Bool { !working.isEmpty }

    /// The toolbar text: "Working: Generate", "Connected: Claude Code", "2 agents" or "No agent".
    var summary: String {
        if let tool = working.last?.tool { return "Working: \(Self.title(tool: tool))" }
        switch agents.count {
        case 0: return "No agent"
        case 1: return "Connected: \(agents[0].name)"
        default: return "\(agents.count) agents"
        }
    }

    /// The hover text: who is connected and the last few actions with times.
    func detail(timeFormat: Date.FormatStyle = .dateTime.hour().minute().second()) -> String {
        var lines: [String] = []
        if agents.isEmpty {
            lines.append("No agent is connected. Agents such as Claude Code or Codex connect over MCP (see docs/agents.md).")
        } else {
            lines += agents.map { "\($0.name), connected since \($0.since.formatted(timeFormat))" }
        }
        if !recent.isEmpty {
            lines.append("")
            lines.append("Recent actions:")
            for action in recent.reversed() {
                var line = "\(action.date.formatted(timeFormat))  \(Self.title(tool: action.tool))"
                if action.count > 1 { line += " ×\(action.count)" }
                if let agent = action.agent, agents.count > 1 || !agents.contains(where: { $0.name == agent }) { line += " (\(agent))" }
                if action.ok == false { line += " (failed)" }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    private func name(of session: String?) -> String? {
        agents.first { $0.session == session }?.name
    }

    /// The client's own name from MCP `initialize`, made readable: "claude-code" → "Claude Code".
    static func displayName(client: String) -> String {
        let lower = client.lowercased()
        if lower.contains("claude") { return lower.contains("code") ? "Claude Code" : "Claude" }
        if lower.contains("codex") { return "Codex" }
        let trimmed = client.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Agent" : trimmed
    }

    /// "get_run_status" → "Get run status".
    static func title(tool: String) -> String {
        let words = tool.split(separator: "_").joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// The toolbar status: a dot (or spinner while working) and the summary; hover for details.
struct AgentStatusView: View {
    let status: AgentStatus

    var body: some View {
        HStack(spacing: 6) {
            if status.isWorking {
                ProgressView().controlSize(.mini)
            } else {
                Circle()
                    .fill(status.isConnected ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 8, height: 8)
            }
            Text(status.summary)
                .font(.callout)
                .foregroundStyle(status.isConnected || status.isWorking ? .primary : .secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .help(status.detail())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Agent: \(status.summary)")
    }
}
