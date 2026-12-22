/// An action requested from the keyboard or a gamepad.
public enum InputCommand: Equatable, Sendable {
    case move(GridDirection)
    case activate, back, menu, toggleFilter
}

/// The controls held at one moment.
public struct GamepadState: Equatable, Sendable {
    public var direction: GridDirection?
    /// Held buttons, as the commands they trigger.
    public var buttons: [InputCommand]

    public init(direction: GridDirection? = nil, buttons: [InputCommand] = []) {
        self.direction = direction
        self.buttons = buttons
    }

    /// The dominant direction of a stick or D-pad, or nil near the center. Up is positive.
    public static func direction(x: Float, y: Float) -> GridDirection? {
        guard max(abs(x), abs(y)) >= 0.5 else { return nil }
        if abs(x) > abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .up : .down
    }
}

/// Turns successive gamepad states into commands, repeating a held direction.
public struct GamepadTracker: Sendable {
    static let repeatDelay = 0.4
    static let repeatInterval = 0.1

    /// Controls already held at the start, for example while returning from a game, are
    /// ignored until everything is released.
    private var isWaitingForRelease = true
    private var previous = GamepadState()
    private var nextRepeat = 0.0

    public init() {}

    /// - Parameter time: A monotonic time in seconds.
    public mutating func update(_ state: GamepadState, at time: Double) -> [InputCommand] {
        if isWaitingForRelease {
            isWaitingForRelease = state != GamepadState()
            return []
        }
        defer { previous = state }
        var commands = state.buttons.filter { !previous.buttons.contains($0) }
        if let direction = state.direction {
            if direction != previous.direction {
                commands.append(.move(direction))
                nextRepeat = time + Self.repeatDelay
            } else if time >= nextRepeat {
                commands.append(.move(direction))
                nextRepeat = time + Self.repeatInterval
            }
        }
        return commands
    }
}
