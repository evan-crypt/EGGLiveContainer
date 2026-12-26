//
//  LCScreenShareView.swift
//  LiveContainer
//

import SwiftUI
import ReplayKit

private struct SharePicker: UIViewRepresentable {
    let helperId: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        view.preferredExtension = helperId
        view.showsMicrophoneButton = false
        return view
    }

    func updateUIView(_ view: RPSystemBroadcastPickerView, context: Context) {}
}

private struct ShareStatus: Decodable {
    let state: String
    let frames: Int
    let audio: Int
    let width: Int
    let height: Int
    let peak: Double
    let date: Date

    var isStale: Bool {
        state == "Recording" && Date().timeIntervalSince(date) > 5
    }

    static func load() -> ShareStatus? {
        guard let folder = LCSharedUtils.appGroupPath(),
              let data = try? Data(contentsOf: folder.appendingPathComponent("ScreenShare.plist")) else { return nil }
        return try? PropertyListDecoder().decode(ShareStatus.self, from: data)
    }
}

struct LCScreenShareView: View {
    @State private var status = ShareStatus.load()

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let helperId = Bundle.main.builtInPlugInsURL
        .flatMap { Bundle(url: $0.appendingPathComponent("ScreenShare.appex")) }?
        .bundleIdentifier

    var body: some View {
        List {
            Section {
                if let helperId {
                    HStack {
                        Text("Start or stop")
                        Spacer()
                        SharePicker(helperId: helperId)
                            .frame(width: 60, height: 60)
                    }
                } else {
                    Text("The recording helper is missing. Reinstall and choose Keep App Extensions.")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("This only tests that the helper receives your screen. No video is saved or sent, and guest apps can't use it yet.")
            }

            Section {
                if let status {
                    row("State", status.isStale ? "No new frames" : status.state)
                    row("Video frames", "\(status.frames)")
                    row("Video size", "\(status.width) x \(status.height)")
                    row("Audio buffers", "\(status.audio)")
                    row("Peak memory", String(format: "%.1f MB", status.peak))
                    row("Last update", status.date.formatted(date: .omitted, time: .standard))
                } else {
                    Text("No recording yet")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Result")
            }
        }
        .navigationTitle("Screen Share Test")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(timer) { _ in status = ShareStatus.load() }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}
