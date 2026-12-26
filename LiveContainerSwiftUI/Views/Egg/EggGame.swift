//
//  EggGame.swift
//  LiveContainer
//

import Foundation

struct EggUpgrade: Identifiable {
	let id: String
	let name: String
	let icon: String
	let baseCost: Double
	let perTap: Double
	let perSecond: Double
}

final class EggGame: ObservableObject {
	static let upgrades: [EggUpgrade] = [
		EggUpgrade(id: "spoon", name: "Golden Spoon", icon: "fork.knife", baseCost: 15, perTap: 1, perSecond: 0),
		EggUpgrade(id: "hen", name: "Hen", icon: "bird", baseCost: 50, perTap: 0, perSecond: 0.5),
		EggUpgrade(id: "coop", name: "Chicken Coop", icon: "house", baseCost: 500, perTap: 0, perSecond: 4),
		EggUpgrade(id: "farm", name: "Egg Farm", icon: "leaf", baseCost: 5_000, perTap: 0, perSecond: 20),
		EggUpgrade(id: "factory", name: "Egg Factory", icon: "building.2", baseCost: 50_000, perTap: 0, perSecond: 100),
		EggUpgrade(id: "rocket", name: "Space Hen", icon: "airplane", baseCost: 750_000, perTap: 0, perSecond: 800)
	]

	private let defaults = UserDefaults.standard
	private static let eggsKey = "LCEgg.count"
	private static let totalKey = "LCEgg.total"
	private static let ownedKey = "LCEgg.owned"

	@Published private(set) var eggs: Double
	@Published private(set) var totalEggs: Double
	@Published private(set) var owned: [String: Int]

	init() {
		eggs = defaults.double(forKey: Self.eggsKey)
		totalEggs = defaults.double(forKey: Self.totalKey)
		owned = defaults.dictionary(forKey: Self.ownedKey) as? [String: Int] ?? [:]
	}

	var perTap: Double {
		1 + Self.upgrades.reduce(0) { $0 + $1.perTap * Double(count(of: $1)) }
	}

	var perSecond: Double {
		Self.upgrades.reduce(0) { $0 + $1.perSecond * Double(count(of: $1)) }
	}

	func count(of upgrade: EggUpgrade) -> Int {
		owned[upgrade.id] ?? 0
	}

	func cost(of upgrade: EggUpgrade) -> Double {
		(upgrade.baseCost * pow(1.15, Double(count(of: upgrade)))).rounded(.up)
	}

	func canAfford(_ upgrade: EggUpgrade) -> Bool {
		eggs >= cost(of: upgrade)
	}

	@discardableResult
	func tap() -> Double {
		let gained = perTap
		add(gained)
		return gained
	}

	func tick(_ seconds: Double) {
		let rate = perSecond
		guard rate > 0 else { return }
		add(rate * seconds)
	}

	func buy(_ upgrade: EggUpgrade) {
		let price = cost(of: upgrade)
		guard eggs >= price else { return }
		eggs -= price
		owned[upgrade.id, default: 0] += 1
		save()
	}

	private func add(_ amount: Double) {
		eggs += amount
		totalEggs += amount
		save()
	}

	private func save() {
		defaults.set(eggs, forKey: Self.eggsKey)
		defaults.set(totalEggs, forKey: Self.totalKey)
		defaults.set(owned, forKey: Self.ownedKey)
	}

	static func format(_ value: Double) -> String {
		let units = ["", "K", "M", "B", "T", "Qa", "Qi", "Sx"]
		var v = value.rounded(.down)
		var i = 0
		while v >= 1000 && i < units.count - 1 {
			v /= 1000
			i += 1
		}
		return i == 0 ? String(Int(v)) : String(format: "%.1f%@", v, units[i])
	}

	static func formatRate(_ value: Double) -> String {
		value < 10 && value != value.rounded(.down) ? String(format: "%.1f", value) : format(value)
	}
}
