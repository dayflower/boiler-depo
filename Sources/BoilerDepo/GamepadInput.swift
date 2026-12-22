import AppKit
import BoilerDepoCore
import GameController
import Observation

/// Reads connected gamepads while the app is in front.
@MainActor @Observable
final class GamepadInput {
    /// SF Symbols for the buttons of the connected gamepad.
    struct Symbols: Equatable {
        let activate: String
        let back: String
        let menu: String
        let toggleFilter: String
    }

    /// Nil when no gamepad is connected.
    private(set) var symbols: Symbols?

    /// Reports commands until the task is cancelled.
    func run(_ handle: (InputCommand) -> Void) async {
        var tracker = GamepadTracker()
        while !Task.isCancelled {
            let pads = GCController.controllers().compactMap(\.extendedGamepad)
            let symbols = pads.first.map(Self.symbols)
            if symbols != self.symbols { self.symbols = symbols }

            // Games receive the same input, so ignore it unless this app is in use.
            if !pads.isEmpty, NSApp.isActive, NSApp.keyWindow != nil {
                let time = ProcessInfo.processInfo.systemUptime
                tracker.update(Self.state(of: pads), at: time).forEach(handle)
                try? await Task.sleep(for: .milliseconds(16))
            } else {
                tracker = GamepadTracker()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private static func state(of pads: [GCExtendedGamepad]) -> GamepadState {
        var state = GamepadState()
        for pad in pads {
            for stick in [pad.dpad, pad.leftThumbstick] where state.direction == nil {
                state.direction = GamepadState.direction(
                    x: stick.xAxis.value, y: stick.yAxis.value)
            }
            let buttons: [(GCControllerButtonInput, InputCommand)] = [
                (pad.buttonA, .activate), (pad.buttonB, .back),
                (pad.buttonX, .menu), (pad.buttonY, .toggleFilter),
            ]
            state.buttons += buttons.filter { $0.0.isPressed }.map(\.1)
        }
        return state
    }

    private static func symbols(for pad: GCExtendedGamepad) -> Symbols {
        Symbols(
            activate: pad.buttonA.sfSymbolsName ?? "a.circle",
            back: pad.buttonB.sfSymbolsName ?? "b.circle",
            menu: pad.buttonX.sfSymbolsName ?? "x.circle",
            toggleFilter: pad.buttonY.sfSymbolsName ?? "y.circle")
    }
}
