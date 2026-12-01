// Dein Zuhause aus Apple Home (HomeKit): Räume, Geräte, Szenen – live, mit Schalten.
// Fest gesperrt: alles, was nach dem Nova-Server klingt (Steckdose des Mini-PCs), dazu Geräte, die Basti selbst sperrt.
import Foundation
import HomeKit
import SwiftUI

@MainActor
final class Haus: NSObject, ObservableObject, HMHomeManagerDelegate, HMAccessoryDelegate {
    static let shared = Haus()
    @Published var heim: HMHome?
    @Published var bereit = false
    @Published var takt = 0                                 // zählt hoch, wenn sich ein Wert ändert (Ansicht frischt auf)
    @Published var gesperrt: Set<UUID> = Set((UserDefaults.standard.array(forKey: "nova.haus.gesperrt") as? [String] ?? []).compactMap(UUID.init))
    private var manager: HMHomeManager?

    func starte() {
        guard manager == nil else { return }
        let m = HMHomeManager()
        m.delegate = self
        manager = m
    }

    nonisolated func homeManagerDidUpdateHomes(_ m: HMHomeManager) {
        Task { @MainActor in
            self.heim = m.homes.first(where: { $0.isPrimary }) ?? m.homes.first
            self.bereit = true
            self.beobachte()
        }
    }

    nonisolated func homeManager(_ m: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        Task { @MainActor in self.bereit = true }
    }

    private func beobachte() {
        for a in heim?.accessories ?? [] {
            a.delegate = self
            for c in a.services.flatMap(\.characteristics) where Self.wichtig.contains(c.characteristicType) {
                c.readValue { _ in Task { @MainActor in self.takt += 1 } }
                if c.properties.contains(HMCharacteristicPropertySupportsEventNotification) { c.enableNotification(true) { _ in } }
            }
        }
    }

    nonisolated func accessory(_ a: HMAccessory, service: HMService, didUpdateValueFor c: HMCharacteristic) {
        Task { @MainActor in self.takt += 1 }
    }
    nonisolated func accessoryDidUpdateReachability(_ a: HMAccessory) { Task { @MainActor in self.takt += 1 } }

    static let wichtig: Set<String> = [HMCharacteristicTypePowerState, HMCharacteristicTypeBrightness, HMCharacteristicTypeCurrentTemperature,
                                       HMCharacteristicTypeTargetTemperature, HMCharacteristicTypeCurrentPosition, HMCharacteristicTypeTargetPosition,
                                       HMCharacteristicTypeContactState, HMCharacteristicTypeMotionDetected, HMCharacteristicTypeCurrentRelativeHumidity,
                                       HMCharacteristicTypeCurrentLockMechanismState, HMCharacteristicTypeActive]

    // MARK: Sperre

    /// Die Steckdose des Nova-Servers darf nie geschaltet werden – auch nicht aus Versehen.
    func istGesperrt(_ a: HMAccessory) -> Bool {
        if gesperrt.contains(a.uniqueIdentifier) { return true }
        let n = (a.name + " " + (a.room?.name ?? "")).lowercased()
        return n.contains("server") || n.contains("mini-pc") || n.contains("minipc") || n.contains("mini pc") || n.contains("nova")
    }

    func schalteSperre(_ a: HMAccessory) {
        if gesperrt.contains(a.uniqueIdentifier) { gesperrt.remove(a.uniqueIdentifier) } else { gesperrt.insert(a.uniqueIdentifier) }
        UserDefaults.standard.set(gesperrt.map(\.uuidString), forKey: "nova.haus.gesperrt")
    }

    // MARK: Werte lesen und schreiben

    func merkmal(_ a: HMAccessory, _ typ: String) -> HMCharacteristic? {
        a.services.lazy.flatMap(\.characteristics).first { $0.characteristicType == typ }
    }

    func istAn(_ a: HMAccessory) -> Bool? {
        if let c = merkmal(a, HMCharacteristicTypePowerState) { return (c.value as? Bool) ?? ((c.value as? NSNumber)?.boolValue) }
        if let c = merkmal(a, HMCharacteristicTypeActive) { return (c.value as? NSNumber)?.intValue == 1 }
        return nil
    }

    func schalte(_ a: HMAccessory) {
        guard !istGesperrt(a), a.isReachable else { return }
        if let c = merkmal(a, HMCharacteristicTypePowerState) {
            c.writeValue(!(istAn(a) ?? false)) { _ in Task { @MainActor in self.takt += 1 } }
        } else if let c = merkmal(a, HMCharacteristicTypeActive) {
            c.writeValue((istAn(a) ?? false) ? 0 : 1) { _ in Task { @MainActor in self.takt += 1 } }
        } else if let c = merkmal(a, HMCharacteristicTypeTargetPosition) {      // Rollo: auf oder zu
            let jetzt = (merkmal(a, HMCharacteristicTypeCurrentPosition)?.value as? NSNumber)?.intValue ?? 0
            c.writeValue(jetzt > 50 ? 0 : 100) { _ in Task { @MainActor in self.takt += 1 } }
        }
    }

    func setze(_ a: HMAccessory, _ typ: String, _ wert: Any) {
        guard !istGesperrt(a), let c = merkmal(a, typ) else { return }
        c.writeValue(wert) { _ in Task { @MainActor in self.takt += 1 } }
    }

    func fuehreAus(_ s: HMActionSet) {
        // Szenen, die eine gesperrte Steckdose schalten würden, werden nicht ausgeführt
        let betroffen = s.actions.compactMap { (($0 as NSObject).value(forKey: "characteristic") as? HMCharacteristic)?.service?.accessory }
        guard !betroffen.contains(where: istGesperrt) else { return }
        heim?.executeActionSet(s) { _ in Task { @MainActor in self.takt += 1 } }
    }

    func szeneGesperrt(_ s: HMActionSet) -> Bool {
        s.actions.compactMap { (($0 as NSObject).value(forKey: "characteristic") as? HMCharacteristic)?.service?.accessory }.contains(where: istGesperrt)
    }

    /// Kurzer Zustand für die Kachel, z. B. „An“, „60 %“, „21,5°“, „Offen“
    func zustand(_ a: HMAccessory) -> String {
        if !a.isReachable { return "Keine Antwort" }
        if let p = merkmal(a, HMCharacteristicTypeCurrentPosition)?.value as? NSNumber {
            return p.intValue >= 98 ? "Offen" : p.intValue <= 2 ? "Geschlossen" : "\(p.intValue) % offen"
        }
        if let an = istAn(a) {
            if an, let h = merkmal(a, HMCharacteristicTypeBrightness)?.value as? NSNumber { return "\(h.intValue) %" }
            return an ? "An" : "Aus"
        }
        if let t = merkmal(a, HMCharacteristicTypeCurrentTemperature)?.value as? NSNumber {
            return t.doubleValue.formatted(.number.precision(.fractionLength(1))) + "°"
        }
        if let k = merkmal(a, HMCharacteristicTypeContactState)?.value as? NSNumber { return k.intValue == 0 ? "Geschlossen" : "Offen" }
        if let b = merkmal(a, HMCharacteristicTypeMotionDetected)?.value as? Bool { return b ? "Bewegung" : "Ruhig" }
        if let l = merkmal(a, HMCharacteristicTypeCurrentLockMechanismState)?.value as? NSNumber { return l.intValue == 1 ? "Verriegelt" : "Offen" }
        return ""
    }

    static func symbol(_ a: HMAccessory) -> String {
        switch a.category.categoryType {
        case HMAccessoryCategoryTypeLightbulb: return "lightbulb.fill"
        case HMAccessoryCategoryTypeOutlet: return "poweroutlet.type.f.fill"
        case HMAccessoryCategoryTypeSwitch, HMAccessoryCategoryTypeProgrammableSwitch: return "light.switch.on.fill"
        case HMAccessoryCategoryTypeFan: return "fan.fill"
        case HMAccessoryCategoryTypeThermostat: return "thermometer.medium"
        case HMAccessoryCategoryTypeSensor: return "sensor.fill"
        case HMAccessoryCategoryTypeDoorLock: return "lock.fill"
        case HMAccessoryCategoryTypeDoor, HMAccessoryCategoryTypeGarageDoorOpener: return "door.left.hand.closed"
        case HMAccessoryCategoryTypeWindow: return "window.vertical.closed"
        case HMAccessoryCategoryTypeWindowCovering: return "blinds.vertical.closed"
        case HMAccessoryCategoryTypeVideoDoorbell, HMAccessoryCategoryTypeIPCamera: return "video.fill"
        case HMAccessoryCategoryTypeAirPurifier: return "air.purifier.fill"
        case HMAccessoryCategoryTypeSpeaker: return "hifispeaker.fill"
        case HMAccessoryCategoryTypeTelevision: return "tv.fill"
        default: return "square.grid.2x2.fill"
        }
    }

    static func farbe(_ a: HMAccessory) -> Color {
        switch a.category.categoryType {
        case HMAccessoryCategoryTypeLightbulb: return .yellow
        case HMAccessoryCategoryTypeOutlet, HMAccessoryCategoryTypeSwitch: return .green
        case HMAccessoryCategoryTypeThermostat: return .orange
        case HMAccessoryCategoryTypeFan, HMAccessoryCategoryTypeAirPurifier: return .cyan
        case HMAccessoryCategoryTypeWindowCovering: return .blue
        default: return .white
        }
    }
}
