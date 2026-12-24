import Foundation
import Testing
@testable import OwnPassCore

struct DomainTests {
    /// RFC 6238, appendix B, with the key "12345678901234567890".
    @Test func makesTheCodeOfTheRFC() {
        let value = "otpauth://totp/x?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&digits=8"

        let code = totpCode(value, now: Date(timeIntervalSince1970: 59))

        #expect(code?.code == "94287082")
        #expect(code?.left == 1)
    }

    @Test func neverMakesABuiltInSecretVisible() throws {
        let given = try JSON.parse(#"[{"id":"login","label":"Login","fields":[{"name":"password","label":"Password"}]}]"#)

        let types = mergeTypes(try #require(given.arrayValue))

        #expect(types.first { $0.id == "login" }?.fields.first { $0.name == "password" }?.secret == true)
    }

    @Test(arguments: ["javascript:alert(1)", "file:///etc/passwd", "https://", "https://exa mple.com"])
    func opensOnlyWebAddresses(value: String) {
        #expect(safeURL(value) == nil)
    }

    @Test func drawsAnEAN13Number() {
        let bars = ean13("4006381333931")

        #expect(bars?.count == 95)
    }

    @Test(arguments: ["4006381333932", "40063813", "abcdefghijkl"])
    func refusesANumberThatIsNoEAN13(number: String) {
        #expect(ean13(number) == nil)
    }

    @Test func countsNoDaysForADateThatDoesNotExist() {
        #expect(daysUntil("2027-02-30") == nil)
    }

    @Test func makesAPassphraseOfTheAskedLength() {
        let made = wordPassphrase(count: 4, separator: " ", capitalize: false, number: false)

        #expect(made.text.split(separator: " ").count == 4)
    }
}
