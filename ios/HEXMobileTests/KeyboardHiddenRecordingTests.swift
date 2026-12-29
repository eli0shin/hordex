import XCTest
@testable import HEX

/// iOS hides the keyboard for a moment as an iPhone Duo turns, and `viewWillDisappear` used to end
/// the in-keyboard recording there.
final class KeyboardHiddenRecordingTests: XCTestCase {
    private let chunks = (1...6).map { Data([UInt8($0)]) }

    /// What `KeyboardLocalDictation` writes to the recording as `chunks` come in.
    private func record(_ chunks: ArraySlice<Data>, in hidden: inout KeyboardHiddenRecording) -> [Data] {
        chunks.compactMap { hidden.hear($0) }
    }

    func testARecordingGoesOnThroughATurnWithEveryChunkInOrder() {
        var hidden = KeyboardHiddenRecording()
        var written = record(chunks[0..<2], in: &hidden)
        XCTAssertEqual(hidden.hide(at: 102, appearance: 1, appInBackground: false), .waits)
        written += record(chunks[2..<4], in: &hidden)
        XCTAssertEqual(written, Array(chunks[0..<2]), "not known yet to be a turn")
        written += hidden.comeBack() ?? []
        written += record(chunks[4..<6], in: &hidden)
        XCTAssertEqual(written, chunks)
        XCTAssertEqual(hidden.length(from: 100, to: 106), 6)
    }

    func testARecordingGoesOnThroughOneTurnAfterAnother() {
        var hidden = KeyboardHiddenRecording()
        var written: [Data] = []
        for (index, chunk) in chunks.enumerated() {
            XCTAssertEqual(hidden.hide(at: 100 + Double(index), appearance: 1, appInBackground: false), .waits)
            XCTAssertNil(hidden.hear(chunk))
            written += hidden.comeBack() ?? []
        }
        XCTAssertEqual(written, chunks)
    }

    func testAKeyboardPutAwayKeepsWhatWasSaidUntilItHid() {
        var hidden = KeyboardHiddenRecording()
        let written = record(chunks[0..<2], in: &hidden)
        XCTAssertEqual(hidden.hide(at: 102, appearance: 1, appInBackground: false), .waits)
        XCTAssertEqual(hidden.hide(at: 102.5, appearance: 1, appInBackground: false), .alreadyHidden)
        XCTAssertEqual(written + record(chunks[2..<6], in: &hidden), Array(chunks[0..<2]))
        let ended = 102 + KeyboardHiddenRecording.comesBackWithin
        XCTAssertEqual(hidden.length(from: 100, to: ended), 2, "\"Stopped at 0:02\"")
    }

    func testLeavingTheAppOrLockingEndsTheRecordingAtOnce() {
        var hidden = KeyboardHiddenRecording()
        XCTAssertEqual(hidden.hide(at: 102, appearance: 1, appInBackground: true), .ends)
        XCTAssertNil(hidden.comeBack())
        XCTAssertEqual(hidden.length(from: 100, to: 102), 2)
    }

    func testAKeyboardThatNeverHidHasNothingToCatchUpOn() {
        var hidden = KeyboardHiddenRecording()
        XCTAssertEqual(record(chunks[...], in: &hidden), chunks)
        XCTAssertNil(hidden.comeBack())
    }

    func testARecordingWhoseFirstAudioComesWhileHiddenHasNoLengthUntilItIsBack() {
        var hidden = KeyboardHiddenRecording()
        XCTAssertEqual(hidden.hide(at: 100, appearance: 1, appInBackground: false), .waits)
        XCTAssertNil(hidden.hear(chunks[0]))
        XCTAssertEqual(hidden.length(from: 101, to: 103), 0)
        XCTAssertEqual(hidden.comeBack(), [chunks[0]])
        XCTAssertEqual(hidden.length(from: 101, to: 103), 2)
    }

    func testOnlyAKeyboardThatAppearedLaterTakesTheRecordingOver() {
        var hidden = KeyboardHiddenRecording()
        XCTAssertFalse(hidden.mayGoOn(in: 3), "its own keyboard still shows")
        XCTAssertEqual(hidden.hide(at: 100, appearance: 2, appInBackground: false), .waits)
        XCTAssertFalse(hidden.mayGoOn(in: 1), "iOS left this one under another")
        XCTAssertTrue(hidden.mayGoOn(in: 3))
        XCTAssertNotNil(hidden.comeBack())
        XCTAssertFalse(hidden.mayGoOn(in: 4), "a keyboard went on with it already")
    }
}
