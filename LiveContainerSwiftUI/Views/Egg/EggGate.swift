//
//  EggGate.swift
//  LiveContainer
//

import SwiftUI
import LocalAuthentication

enum EggLock {
	static var isUnlocked = false

	static func scanFace() async -> Bool {
		let context = LAContext()
		context.localizedFallbackTitle = ""
		let result = try? await context.evaluatePolicy(
			.deviceOwnerAuthenticationWithBiometrics,
			localizedReason: "Unlock the app"
		)
		return result ?? false
	}
}

struct EggGate<Content: View>: View {
	@ViewBuilder var content: () -> Content

	@Environment(\.scenePhase) private var scenePhase
	@State private var shouldAsk = true
	@State private var isUnlocked = EggLock.isUnlocked
	@State private var pendingURLs: [URL] = []

	var body: some View {
		Group {
			if isUnlocked {
				content()
					.transition(.opacity)
			} else {
				EggClickerView()
					.transition(.opacity)
					.onOpenURL { url in
						pendingURLs.append(url)
					}
					.onAppear { updatePhase(scenePhase) }
					.onChange(of: scenePhase) { updatePhase($0) }
			}
		}
	}

	private func updatePhase(_ phase: ScenePhase) {
		if phase == .background {
			shouldAsk = true
		} else if phase == .active, shouldAsk {
			shouldAsk = false
			Task { @MainActor in await askFace() }
		}
	}

	@MainActor
	private func askFace() async {
		if !EggLock.isUnlocked {
			guard await EggLock.scanFace() else { return }
			EggLock.isUnlocked = true
		}
		guard !isUnlocked else { return }
		withAnimation(.easeInOut(duration: 0.35)) { isUnlocked = true }
		replayPendingURLs()
	}

	private func replayPendingURLs() {
		let urls = pendingURLs
		pendingURLs.removeAll()
		guard !urls.isEmpty else { return }
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
			for url in urls where !url.isFileURL {
				UIApplication.shared.open(url)
			}
		}
	}
}
