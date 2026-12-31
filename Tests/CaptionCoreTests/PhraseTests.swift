import XCTest
import CaptionCore

final class PhraseTests: XCTestCase {
    func testPauseAndReset() {
        var p = Phrases()
        let quiet = [Float](repeating: 0, count: 1600)
        for _ in 0..<100 { XCTAssertNil(p.append(quiet)) }
        XCTAssertNil(p.append([Float](repeating: 0.2, count: 3200)))
        for _ in 0..<3 { XCTAssertNil(p.append(quiet)) }
        XCTAssertEqual(p.append(quiet)?.count, 12000)
        XCTAssertNil(p.append(quiet))
    }

    func testContinuousAudio() {
        var p = Phrases()
        let block = [Float](repeating: 0.1, count: 1600)
        for _ in 0..<39 { XCTAssertNil(p.append(block)) }
        XCTAssertEqual(p.append(block)?.count, 64000)
    }

    func testContext() {
        var d = Dialogue()
        XCTAssertTrue(d.prompt(for: "猫", english: false).contains("简体中文"))
        _ = d.prompt(for: "犬", english: false)
        _ = d.prompt(for: "鳥", english: false)
        let prompt = d.prompt(for: "魚", english: true)
        XCTAssertFalse(prompt.contains("猫"))
        XCTAssertTrue(prompt.contains("犬 / 鳥"))
        XCTAssertTrue(prompt.contains("English"))
    }
}
