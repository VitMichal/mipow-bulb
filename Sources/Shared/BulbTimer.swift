import CoreBluetooth
import Foundation

/// The bulb's built-in timers (Android app: MiModeColorActionActivity). They run on the bulb itself,
/// so the light turns on at the set time even when no phone or watch is around – as long as the bulb
/// stays powered (cutting the power resets its clock and timers).
extension BulbProtocol {
    /// Timers: write one slot, read all of them.
    static let timer = CBUUID(string: "FFFE")

    /// Timer slots. Slot 0 is the "Wake" timer, slot 1 "Sleep"; 2 and 3 are extra timers.
    static let wakeSlot: UInt8 = 0

    enum TimerAction: UInt8 {
        case noChange = 0, brighten = 1, dim = 2, off = 4
    }

    /// Models that take the short 13-byte timer command (no "repeat daily" bytes).
    private static let shortTimerModels: Set<String> = ["FF00", "FF01", "FF02", "FF06", "FF07", "FF08"]
    /// Models whose "off" command carries the repeat bytes too (Android: isRepeatDevice()).
    private static let nonRepeatModels: Set<String> = shortTimerModels.union(["FF03"])

    /// Sets a timer. The command also carries the current time, which sets the bulb's clock.
    ///
    /// Layout: `[slot, action, now ss, now mm, now hh, 00, start mm, start hh, W, R, G, B, fade-in min]`,
    /// plus `[repeat, repeat]` on newer models.
    static func timerPayload(serviceID: String?, slot: UInt8 = wakeSlot, action: TimerAction = .brighten,
                             hour: Int, minute: Int, now: Date = Date(),
                             white: UInt8, red: UInt8, green: UInt8, blue: UInt8,
                             fadeMinutes: Int, repeatDaily: Bool) -> Data {
        let t = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        var bytes: [UInt8] = [
            slot, action.rawValue,
            UInt8(t.second ?? 0), UInt8(t.minute ?? 0), UInt8(t.hour ?? 0), 0,
            UInt8(minute), UInt8(hour),
            white, red, green, blue,
            UInt8(min(30, max(0, fadeMinutes))),
        ]
        if !shortTimerModels.contains(serviceID ?? "") {
            let r: UInt8 = repeatDaily ? 1 : 0
            bytes += [r, r]
        }
        return Data(bytes)
    }

    /// Turns a timer off.
    static func timerOffPayload(serviceID: String?, slot: UInt8 = wakeSlot) -> Data {
        var bytes: [UInt8] = [slot, TimerAction.off.rawValue] + Array(repeating: 0, count: 11)
        if !nonRepeatModels.contains(serviceID ?? "") { bytes += [0, 0] }
        return Data(bytes)
    }

    struct TimerState: Equatable {
        var isOn: Bool
        var hour: Int
        var minute: Int
    }

    /// Reads one slot from the `FFFE` value: three bytes per slot, `[action, hour, minute]`.
    static func parseTimer(_ data: Data, slot: Int = Int(wakeSlot)) -> TimerState? {
        let bytes = [UInt8](data)
        let i = slot * 3
        guard bytes.count >= i + 3 else { return nil }
        let action = bytes[i], hour = Int(bytes[i + 1]), minute = Int(bytes[i + 2])
        let isOn = action != TimerAction.off.rawValue && action != TimerAction.noChange.rawValue
            && hour < 24 && minute < 60
        return TimerState(isOn: isOn, hour: min(hour, 23), minute: min(minute, 59))
    }
}
