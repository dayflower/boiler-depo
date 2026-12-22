import Testing

@testable import BoilerDepoCore

@Suite struct GridNavigationTests {
    @Test(arguments: [(150.0, 1), (319, 1), (320, 2), (820, 4), (0, 1)])
    func fitsColumns(width: Double, expected: Int) {
        #expect(GridNavigation.columnCount(width: width, minimum: 150, spacing: 20) == expected)
    }

    // Seven items in three columns: 0 1 2 / 3 4 5 / 6
    @Test(arguments: [
        (0, GridDirection.left, 0), (3, .left, 2), (2, .right, 3), (6, .right, 6),
        (1, .up, 1), (4, .up, 1), (1, .down, 4), (3, .down, 6), (5, .down, 6), (6, .down, 6),
    ])
    func moves(from: Int, direction: GridDirection, expected: Int) {
        #expect(
            GridNavigation.destination(from: from, direction: direction, columns: 3, count: 7)
                == expected)
    }

    @Test func staysOnFullLastRow() {
        #expect(GridNavigation.destination(from: 4, direction: .down, columns: 3, count: 6) == 4)
    }
}

@Suite struct GamepadTrackerTests {
    @Test func readsDominantAxisOutsideDeadZone() {
        #expect(GamepadState.direction(x: 0.3, y: -0.4) == nil)
        #expect(GamepadState.direction(x: 0.9, y: 0.6) == .right)
        #expect(GamepadState.direction(x: 0, y: 1) == .up)
        #expect(GamepadState.direction(x: 0.2, y: -0.8) == .down)
    }

    @Test func ignoresControlsHeldAtStart() {
        var tracker = GamepadTracker()
        let held = GamepadState(buttons: [.activate])
        #expect(tracker.update(held, at: 0) == [])
        #expect(tracker.update(held, at: 1) == [])
        #expect(tracker.update(GamepadState(), at: 2) == [])
        #expect(tracker.update(held, at: 3) == [.activate])
    }

    @Test func buttonsDoNotRepeat() {
        var tracker = GamepadTracker()
        _ = tracker.update(GamepadState(), at: 0)
        #expect(tracker.update(GamepadState(buttons: [.menu]), at: 1) == [.menu])
        #expect(tracker.update(GamepadState(buttons: [.menu]), at: 9) == [])
        #expect(tracker.update(GamepadState(buttons: [.menu, .back]), at: 10) == [.back])
    }

    @Test func heldDirectionRepeatsAfterDelay() {
        var tracker = GamepadTracker()
        _ = tracker.update(GamepadState(), at: 0)
        let down = GamepadState(direction: .down)
        #expect(tracker.update(down, at: 1) == [.move(.down)])
        #expect(tracker.update(down, at: 1.3) == [])
        #expect(tracker.update(down, at: 1.45) == [.move(.down)])
        #expect(tracker.update(down, at: 1.5) == [])
        #expect(tracker.update(down, at: 1.6) == [.move(.down)])
        #expect(tracker.update(GamepadState(direction: .left), at: 1.61) == [.move(.left)])
    }
}
