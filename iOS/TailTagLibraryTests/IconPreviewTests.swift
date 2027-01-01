import XCTest
@testable import TailTag

final class IconPreviewTests: XCTestCase {
    @MainActor
    func testEveryIconHasABundledPreview() async throws {
        let icons = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
        let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        let options = AppIconPickerView.options
        XCTAssertEqual(Set(options.compactMap(\.filename)), Set(alternates.keys))
        XCTAssertTrue(options.contains { $0.filename == nil })
        for option in options {
            XCTAssertNotNil(IconPreview.image(named: option.filename), option.name)
        }
    }
}
