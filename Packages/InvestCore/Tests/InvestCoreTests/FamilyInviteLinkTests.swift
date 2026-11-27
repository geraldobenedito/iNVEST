import XCTest
@testable import InvestCore
final class FamilyInviteLinkTests:XCTestCase {
    func testAcceptsOnlyOriginalHTTPSAppleShareLinks() {
        XCTAssertNotNil(FamilyInviteLink.parse(" https://www.icloud.com/share/example-token \n"))
        XCTAssertNotNil(FamilyInviteLink.parse("https://icloud.com/share/token#family"))
        for value in ["http://icloud.com/share/token","https://icloud.com.evil.test/share/token","https://evil.test/share/token","https://user:password@icloud.com/share/token","https://icloud.com:444/share/token","https://icloud.com/share/","https://icloud.com/photos/token",""] {XCTAssertNil(FamilyInviteLink.parse(value),value)}
    }
}
