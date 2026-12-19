//
//  EggClickerView.swift
//  LiveContainer
//

import SwiftUI

struct EggShape: Shape {
	func path(in rect: CGRect) -> Path {
		let w = rect.width
		let h = rect.height
		var p = Path()
		p.move(to: CGPoint(x: rect.midX, y: rect.minY))
		p.addCurve(
			to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.62),
			control1: CGPoint(x: rect.minX + w * 0.82, y: rect.minY),
			control2: CGPoint(x: rect.maxX, y: rect.minY + h * 0.32)
		)
		p.addCurve(
			to: CGPoint(x: rect.midX, y: rect.maxY),
			control1: CGPoint(x: rect.maxX, y: rect.minY + h * 0.86),
			control2: CGPoint(x: rect.minX + w * 0.78, y: rect.maxY)
		)
		p.addCurve(
			to: CGPoint(x: rect.minX, y: rect.minY + h * 0.62),
			control1: CGPoint(x: rect.minX + w * 0.22, y: rect.maxY),
			control2: CGPoint(x: rect.minX, y: rect.minY + h * 0.86)
		)
		p.addCurve(
			to: CGPoint(x: rect.midX, y: rect.minY),
			control1: CGPoint(x: rect.minX, y: rect.minY + h * 0.32),
			control2: CGPoint(x: rect.minX + w * 0.18, y: rect.minY)
		)
		p.closeSubpath()
		return p
	}
}

private struct EggPop: Identifiable {
	let id = UUID()
	let text: String
	let point: CGPoint
}

private struct EggPopView: View {
	let pop: EggPop
	@State private var rise = false

	var body: some View {
		Text(pop.text)
			.font(.system(size: 26, weight: .heavy, design: .rounded))
			.foregroundStyle(.orange)
			.shadow(color: .black.opacity(0.15), radius: 2, y: 1)
			.position(x: pop.point.x, y: pop.point.y - (rise ? 90 : 0))
			.opacity(rise ? 0 : 1)
			.allowsHitTesting(false)
			.onAppear {
				withAnimation(.easeOut(duration: 0.8)) { rise = true }
			}
	}
}

struct EggClickerView: View {
	var onUnlock: () -> Void

	@StateObject private var game = EggGame()
	@State private var pops: [EggPop] = []
	@State private var isPressed = false
	@State private var showPasscode = false
	@State private var didUnlock = false

	private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
	private let eggSize = CGSize(width: 210, height: 270)

	var body: some View {
		ZStack {
			LinearGradient(
				colors: [Color(red: 1.0, green: 0.95, blue: 0.82), Color(red: 1.0, green: 0.82, blue: 0.62)],
				startPoint: .top,
				endPoint: .bottom
			)
			.ignoresSafeArea()

			VStack(spacing: 0) {
				header
					.padding(.top, 24)

				Spacer(minLength: 12)

				egg

				Spacer(minLength: 12)

				shop
			}
		}
		.overlay(alignment: .topTrailing) { lockButton }
		.onReceive(ticker) { _ in game.tick(0.1) }
		.sheet(isPresented: $showPasscode, onDismiss: {
			if didUnlock { onUnlock() }
		}) {
			EggPasscodeView {
				didUnlock = true
				showPasscode = false
			}
		}
	}

	private var lockButton: some View {
		Button {
			UIImpactFeedbackGenerator(style: .medium).impactOccurred()
			showPasscode = true
		} label: {
			Image(systemName: "lock.fill")
				.font(.system(size: 17, weight: .semibold))
				.foregroundStyle(Color(red: 0.55, green: 0.35, blue: 0.15))
				.frame(width: 40, height: 40)
				.background(Circle().fill(.ultraThinMaterial))
		}
		.buttonStyle(.plain)
		.padding(.top, 8)
		.padding(.trailing, 16)
		.accessibilityLabel("Unlock")
	}

	private var header: some View {
		VStack(spacing: 4) {
			Text(EggGame.format(game.eggs))
				.font(.system(size: 52, weight: .black, design: .rounded))
				.foregroundStyle(Color(red: 0.45, green: 0.25, blue: 0.08))
				.lineLimit(1)
				.minimumScaleFactor(0.5)
			Text(game.eggs == 1 ? "egg" : "eggs")
				.font(.system(.title3, design: .rounded).weight(.semibold))
				.foregroundStyle(Color(red: 0.55, green: 0.35, blue: 0.15))
			Text("\(EggGame.formatRate(game.perSecond)) per second  ·  \(EggGame.format(game.perTap)) per tap")
				.font(.system(.footnote, design: .rounded))
				.foregroundStyle(Color(red: 0.55, green: 0.35, blue: 0.15).opacity(0.8))
				.padding(.top, 2)
		}
		.padding(.horizontal)
	}

	private var egg: some View {
		ZStack {
			Ellipse()
				.fill(.black.opacity(0.12))
				.frame(width: eggSize.width * 0.8, height: 24)
				.blur(radius: 6)
				.offset(y: eggSize.height / 2 + 6)

			EggShape()
				.fill(
					RadialGradient(
						colors: [.white, Color(red: 0.99, green: 0.93, blue: 0.80), Color(red: 0.93, green: 0.80, blue: 0.62)],
						center: UnitPoint(x: 0.38, y: 0.32),
						startRadius: 4,
						endRadius: eggSize.height * 0.75
					)
				)
				.overlay(
					EggShape().stroke(Color(red: 0.85, green: 0.70, blue: 0.50).opacity(0.6), lineWidth: 1.5)
				)
				.frame(width: eggSize.width, height: eggSize.height)
				.shadow(color: .orange.opacity(0.25), radius: 18, y: 8)
				.scaleEffect(isPressed ? 0.92 : 1)
				.animation(.spring(response: 0.25, dampingFraction: 0.5), value: isPressed)
				.contentShape(EggShape())
				.gesture(pressGesture)

			ForEach(pops) { pop in
				EggPopView(pop: pop)
			}
		}
		.frame(width: eggSize.width + 120, height: eggSize.height + 60)
		.coordinateSpace(name: "egg")
	}

	private var pressGesture: some Gesture {
		DragGesture(minimumDistance: 0, coordinateSpace: .named("egg"))
			.onChanged { _ in
				if !isPressed { isPressed = true }
			}
			.onEnded { value in
				isPressed = false
				tap(at: value.location)
			}
	}

	private var shop: some View {
		ScrollView {
			VStack(spacing: 10) {
				ForEach(EggGame.upgrades) { upgrade in
					shopRow(upgrade)
				}
			}
			.padding()
		}
		.frame(maxHeight: 300)
		.background(
			RoundedRectangle(cornerRadius: 28, style: .continuous)
				.fill(.ultraThinMaterial)
				.ignoresSafeArea(edges: .bottom)
		)
	}

	private func shopRow(_ upgrade: EggUpgrade) -> some View {
		let affordable = game.canAfford(upgrade)
		return Button {
			withAnimation(.spring(response: 0.3)) { game.buy(upgrade) }
			UIImpactFeedbackGenerator(style: .medium).impactOccurred()
		} label: {
			HStack(spacing: 14) {
				Image(systemName: upgrade.icon)
					.font(.title3)
					.frame(width: 44, height: 44)
					.background(Circle().fill(Color.orange.opacity(0.18)))
					.foregroundStyle(.orange)
				VStack(alignment: .leading, spacing: 2) {
					Text(upgrade.name)
						.font(.system(.headline, design: .rounded))
					Text(upgrade.perTap > 0
						 ? "+\(EggGame.formatRate(upgrade.perTap)) per tap"
						 : "+\(EggGame.formatRate(upgrade.perSecond)) per second")
						.font(.system(.caption, design: .rounded))
						.foregroundStyle(.secondary)
				}
				Spacer()
				VStack(alignment: .trailing, spacing: 2) {
					Label(EggGame.format(game.cost(of: upgrade)), systemImage: "oval.portrait.fill")
						.font(.system(.subheadline, design: .rounded).weight(.bold))
					Text("Owned: \(game.count(of: upgrade))")
						.font(.system(.caption2, design: .rounded))
						.foregroundStyle(.secondary)
				}
			}
			.padding(12)
			.background(
				RoundedRectangle(cornerRadius: 18, style: .continuous)
					.fill(Color(.systemBackground).opacity(0.7))
			)
			.opacity(affordable ? 1 : 0.5)
		}
		.buttonStyle(.plain)
		.disabled(!affordable)
	}

	private func tap(at point: CGPoint) {
		let gained = game.tap()
		UIImpactFeedbackGenerator(style: .light).impactOccurred()
		let jitter = CGFloat.random(in: -20...20)
		let pop = EggPop(text: "+\(EggGame.format(gained))", point: CGPoint(x: point.x + jitter, y: point.y))
		pops.append(pop)
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
			pops.removeAll { $0.id == pop.id }
		}
	}
}
