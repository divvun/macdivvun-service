import XCTest

final class MessageLocalesTests: XCTestCase {
    func testALanguageIsFollowedByItsShorterForms() {
        XCTAssertEqual(
            messageLocales(for: ["nb-NO", "se-NO", "nb", "zh-Hant-TW"]),
            ["nb-NO", "nb", "se-NO", "se", "zh-Hant-TW", "zh-Hant", "zh"]
        )
    }
}
