import Testing
@testable import DodoShot

struct SensitiveDataDetectorTests {
    private func kinds(in text: String) -> [SensitiveDataDetector.Kind] {
        SensitiveDataDetector.matches(in: text).map(\.kind)
    }

    private func matchedText(in text: String) -> [String] {
        SensitiveDataDetector.matches(in: text).map { String(text[$0.range]) }
    }

    @Test func findsEmailAddresses() {
        #expect(matchedText(in: "Contact ali.veli+test@example.com.tr today") == ["ali.veli+test@example.com.tr"])
    }

    @Test func findsCardNumbersOnlyWhenChecksumIsValid() {
        #expect(kinds(in: "Card 4111 1111 1111 1111 exp 12/29").contains(.creditCard))
        #expect(!kinds(in: "Order 4111 1111 1111 1112").contains(.creditCard))
    }

    @Test func findsValidIBAN() {
        #expect(kinds(in: "IBAN: TR33 0006 1005 1978 6457 8413 26") == [.iban])
        #expect(!kinds(in: "TR33 0006 1005 1978 6457 8413 27").contains(.iban))
    }

    @Test func findsAPIKeysAndTokens() {
        #expect(kinds(in: "export ANTHROPIC_API_KEY=sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345").contains(.secret))
        #expect(kinds(in: "token ghp_abcdefghijklmnopqrstuvwxyz0123456789").contains(.secret))
        #expect(kinds(in: "AKIAIOSFODNN7EXAMPLE").contains(.secret))
    }

    @Test func hidesOnlyTheValueOfLabeledSecrets() {
        #expect(matchedText(in: "Password: hunter2!") == ["hunter2!"])
        #expect(matchedText(in: "Şifre = gizli123") == ["gizli123"])
    }

    @Test func findsIPv4AddressesButNotVersions() {
        #expect(kinds(in: "Server at 192.168.1.20") == [.ipAddress])
        #expect(kinds(in: "Server at 999.168.1.20").isEmpty)
    }

    @Test func findsPhoneNumbers() {
        #expect(kinds(in: "Call +90 532 123 45 67").contains(.phone))
    }

    @Test func leavesOrdinaryTextAlone() {
        #expect(kinds(in: "Release 2.3.0 adds crop and spotlight tools").isEmpty)
    }
}
