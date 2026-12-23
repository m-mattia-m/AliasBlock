import Testing
@testable import AliasBlock

struct EmailAddressTests {
    @Test func ignoresCapitalisationAndSpaces() {
        #expect(EmailAddress(" Shop@Apps.Example.com\n") == EmailAddress("shop@apps.example.com"))
    }

    @Test(arguments: ["", "shop", "@example.com", "shop@", "a@b@example.com", "shop@localhost", "a b@example.com", "a,b@example.com", "shop@example.com."])
    func rejectsInvalidText(text: String) {
        #expect(EmailAddress(text) == nil)
    }

    @Test func addsTheDefaultDomainOnlyWhenNeeded() {
        #expect(EmailAddress("shop", defaultDomain: "example.com")?.description == "shop@example.com")
        #expect(EmailAddress("shop@other.org", defaultDomain: "example.com")?.description == "shop@other.org")
    }

    @Test func secretsNeverShowTheirValue() {
        let account = MigaduAccount(email: "me@example.com", apiKey: Secret("top-secret"))
        var dumped = ""
        dump(account, to: &dumped)
        for text in ["\(account)", String(reflecting: account), dumped] {
            #expect(!text.contains("top-secret"))
        }
    }
}
