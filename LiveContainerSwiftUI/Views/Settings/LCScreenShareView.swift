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

private enum ShareFiles {
    static func url(_ name: String) -> URL? {
        LCSharedUtils.appGroupPath()?.appendingPathComponent(name)
    }

    static func readLog() -> String {
        guard let file = url("ScreenShare.log") else { return "" }
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }

    static func clearApp() {
        guard let file = url("ScreenShareApp.plist") else { return }
        try? FileManager.default.removeItem(at: file)
    }

    static func hasHelper(_ app: LCAppModel) -> Bool {
        let folder = URL(fileURLWithPath: app.appInfo.bundlePath()).appendingPathComponent("PlugIns")
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.contains { item in
            guard item.pathExtension == "appex",
                  let info = NSDictionary(contentsOf: item.appendingPathComponent("Info.plist")),
                  let ext = info["NSExtension"] as? [String: Any] else { return false }
            return ext["NSExtensionPointIdentifier"] as? String == "com.apple.broadcast-services-upload"
        }
    }
}

private struct ShareStatus: Decodable {
    let app: String?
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
        guard let file = ShareFiles.url("ScreenShare.plist"),
              let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListDecoder().decode(ShareStatus.self, from: data)
    }
}

struct LCScreenShareView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @State private var status = ShareStatus.load()
    @State private var log = ShareFiles.readLog()
    @State private var appNames: [String] = []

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
                Text("This only tests that the helper receives your screen. No video is saved or sent. To share from a guest app, use the share button inside that app.")
            }

            Section {
                if appNames.isEmpty {
                    Text("None found")
                        .foregroundStyle(.secondary)
                }
                ForEach(appNames, id: \.self) { Text($0) }
            } header: {
                Text("Apps that can try sharing")
            } footer: {
                Text("If your app is missing, its IPA has no screen share extension.")
            }

            Section {
                if let status {
                    row("App", status.app ?? "Test")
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

            if !log.isEmpty {
                Section {
                    Text(log)
                        .font(.system(.caption2, design: .monospaced))
                    Button("Copy log") { UIPasteboard.general.string = log }
                } header: {
                    Text("Last app log")
                }
            }
        }
        .navigationTitle("Screen Share Test")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ShareFiles.clearApp()
            appNames = sharedModel.apps.filter(ShareFiles.hasHelper).map { $0.appInfo.displayName() }
        }
        .onReceive(timer) { _ in
            status = ShareStatus.load()
            log = ShareFiles.readLog()
        }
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
