import Foundation
import SourceRuntime
import Testing

struct SourceURLTests {
    @Test func escapesStayWhenOtherCharactersNeedEncoding() {
        let url = URL.fromSource("https://example.test/a?f=(x=\"1\"%26%26y)&q=two words")
        #expect(url?.absoluteString == "https://example.test/a?f=(x=%221%22%26%26y)&q=two%20words")
    }

    @Test func aPlainAddressIsUntouched() {
        #expect(URL.fromSource("https://example.test/a%20b?c=1")?.absoluteString == "https://example.test/a%20b?c=1")
    }
}
