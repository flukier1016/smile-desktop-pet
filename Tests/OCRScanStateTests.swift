import Foundation

enum OCRScanStateTests {
    static func run() {
        var state = OCRScanState()
        let now = Date(timeIntervalSince1970: 1_798_185_600)
        let first = state.begin(at: now)!
        expect(state.begin(at: now) == nil, "Only one capture may run at a time")
        state.invalidate()
        state.invalidate()
        expect(state.begin(at: now) == nil, "Invalidation must not open a second capture slot")
        expect(!state.complete(first), "Cancelled OCR must never be accepted")
        expect(state.inFlight == nil, "A cancelled completion must release its slot")
        let second = state.begin(at: now)!
        expect(!state.complete(first), "A duplicate old callback must be ignored")
        expect(state.inFlight == second, "Old callbacks must not release a newer capture")
        expect(state.complete(second), "Current OCR must be accepted")
        expect(!state.complete(second), "A result can only be accepted once")
        var accepted = 0
        for _ in 0..<1000 {
            let request = state.begin(at: now)!
            state.invalidate()
            if state.complete(request) { accepted += 1 }
        }
        expectEqual(accepted, 0, "1000 rapid app switches must not accept a cancelled request")
        let final = state.begin(at: now)!
        expect(state.complete(final), "Rapid cancellation must not leave OCR stuck")

        let lost = state.begin(at: now)!
        expect(state.begin(at: now.addingTimeInterval(59)) == nil, "A slow capture still has its slot")
        let next = state.begin(at: now.addingTimeInterval(60))
        expect(next != nil, "A capture that never reports back must not block the next one forever")
        expect(!state.complete(lost), "The lost capture must not be accepted when it turns up late")
        expect(state.complete(next!), "The next capture must work")
    }
}
