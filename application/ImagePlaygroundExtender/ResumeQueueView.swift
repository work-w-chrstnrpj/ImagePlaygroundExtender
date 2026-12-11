import SwiftUI

/// Shows the queues the daily limit left (ticket 18#AC7): what is left, the next try, Resume now, Pause and Clear,
/// how often to try, and the "Resume when Extender is closed" switch. Hidden when there is no queue.
struct ResumeQueueView: View {
    let controller: ResumeController
    let agent: ResumeAgent
    @State private var agentOn = false
    @State private var agentError: String?

    private static let intervals = [30, 60, 120, 240, 480]

    var body: some View {
        if !controller.queues.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(controller.queues) { queue in
                    HStack {
                        Image(systemName: queue.paused ? "pause.circle" : "clock.arrow.circlepath")
                        Text("\(queue.presetName): \(controller.summary(of: queue))")
                            .textSelection(.enabled)
                        Spacer()
                        Button("Resume now") { Task { await controller.resumeNow(presetID: queue.presetID) } }
                            .disabled(controller.resuming != nil)
                        Button(queue.paused ? "Unpause" : "Pause") { controller.setPaused(!queue.paused, presetID: queue.presetID) }
                        Button("Clear") { controller.clear(presetID: queue.presetID) }
                            .help("Forgets the queue. The images already made and the check marks are kept.")
                    }
                }
                HStack {
                    Picker("Try again every", selection: Binding(get: { controller.retryMinutes }, set: { controller.retryMinutes = $0 })) {
                        ForEach(Self.intervals, id: \.self) { minutes in
                            Text(minutes < 60 ? "\(minutes) minutes" : "\(minutes / 60) hour\(minutes == 60 ? "" : "s")").tag(minutes)
                        }
                    }
                    .fixedSize()
                    Toggle("Resume when Extender is closed", isOn: Binding(get: { agentOn }, set: setAgent))
                        .help("Installs a login item (a launch agent) that reopens Extender in the background when a try is due, also after a restart. A sleeping Mac runs nothing; the try runs after it wakes. The Mac must be logged in, and the screen may need to be unlocked, for Image Playground's window to appear.")
                }
                if let agentError {
                    Text(agentError).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(10)
            .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            .onAppear { agentOn = agent.isInstalled }
        }
    }

    private func setAgent(_ on: Bool) {
        do {
            if on { try agent.install() } else { try agent.uninstall() }
            agentError = nil
        } catch {
            agentError = "Could not \(on ? "turn on" : "turn off") resuming when closed: \(error.localizedDescription)"
        }
        agentOn = agent.isInstalled
    }
}
