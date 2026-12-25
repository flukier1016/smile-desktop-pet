import Foundation

enum OCRScanStateTests {
    static func run() {
        var state = OCRScanState()
        let first = state.begin()!
        expect(state.begin() == nil, "Only one capture may run at a time")
        state.invalidate()
        state.invalidate()
        expect(state.begin() == nil, "Invalidation must not open a second capture slot")
        expect(!state.complete(first), "Cancelled OCR must never be accepted")
        expect(state.inFlight == nil, "A cancelled completion must release its slot")
        let second = state.begin()!
        expect(!state.complete(first), "A duplicate old callback must be ignored")
        expect(state.inFlight == second, "Old callbacks must not release a newer capture")
        expect(state.complete(second), "Current OCR must be accepted")
        expect(!state.complete(second), "A result can only be accepted once")
        var accepted = 0
        for _ in 0..<1000 {
            let request = state.begin()!
            state.invalidate()
            if state.complete(request) { accepted += 1 }
        }
        expectEqual(accepted, 0, "1000 rapid app switches must not accept a cancelled request")
        let final = state.begin()!
        expect(state.complete(final), "Rapid cancellation must not leave OCR stuck")
    }
}
