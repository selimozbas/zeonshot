import Foundation

/// Finds text that usually shouldn't appear in a shared screenshot. Pure and synchronous so it
/// can be unit tested and run off the main actor next to OCR.
nonisolated enum SensitiveDataDetector {
    enum Kind: String, CaseIterable, Sendable {
        case email, phone, creditCard, iban, ipAddress, secret
    }

    struct Match: Equatable, Sendable {
        let kind: Kind
        let range: Range<String.Index>
    }

    static func matches(in text: String) -> [Match] {
        var found: [Match] = []
        let fullRange = NSRange(text.startIndex..., in: text)

        func add(_ kind: Kind, pattern: String, options: NSRegularExpression.Options = [], group: Int = 0, accept: (String) -> Bool = { _ in true }) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for result in regex.matches(in: text, range: fullRange) {
                guard let range = Range(result.range(at: group), in: text), accept(String(text[range])) else { continue }
                found.append(Match(kind: kind, range: range))
            }
        }

        add(.email, pattern: #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, options: .caseInsensitive)
        add(.secret, pattern: secretPatterns.joined(separator: "|"))
        // Labeled values: "password: hunter2", "API key = abc123", "Şifre: ..."
        add(.secret, pattern: #"(?:password|passwd|pwd|passcode|pin|secret|token|api[ _-]?key|şifre|parola)\s*[:=]\s*(\S+)"#, options: .caseInsensitive, group: 1)
        add(.creditCard, pattern: #"\b(?:\d[ -]?){12,18}\d\b"#) { isLuhnValid(digits(in: $0)) }
        add(.iban, pattern: #"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]){11,30}\b"#) { isValidIBAN($0) }
        add(.ipAddress, pattern: #"\b(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\b"#)

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue) {
            for result in detector.matches(in: text, range: fullRange) {
                guard let range = Range(result.range, in: text) else { continue }
                // Card numbers and IBANs also look like long phone numbers; let their checks decide
                guard !found.contains(where: { $0.range.overlaps(range) }), digits(in: String(text[range])).count >= 7 else { continue }
                found.append(Match(kind: .phone, range: range))
            }
        }

        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private static let secretPatterns = [
        #"sk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,}"#,   // Anthropic / OpenAI
        #"gh[pousr]_[A-Za-z0-9]{30,}"#,             // GitHub
        #"github_pat_[A-Za-z0-9_]{30,}"#,
        #"AKIA[0-9A-Z]{16}"#,                        // AWS access key
        #"AIza[0-9A-Za-z_-]{35}"#,                   // Google API key
        #"xox[abprs]-[A-Za-z0-9-]{10,}"#,           // Slack
        #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, // JWT
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#
    ]

    private static func digits(in string: String) -> [Int] {
        string.compactMap(\.wholeNumberValue)
    }

    static func isLuhnValid(_ digits: [Int]) -> Bool {
        guard (13...19).contains(digits.count) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let (index, digit) = item
            guard index % 2 == 1 else { return sum + digit }
            let doubled = digit * 2
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }

    static func isValidIBAN(_ candidate: String) -> Bool {
        let iban = candidate.replacingOccurrences(of: " ", with: "").uppercased()
        guard (15...34).contains(iban.count) else { return false }
        let rearranged = iban.dropFirst(4) + iban.prefix(4)
        var remainder = 0
        for character in rearranged {
            guard let value = character.wholeNumberValue ?? character.letterValue else { return false }
            for digit in String(value) {
                remainder = (remainder * 10 + digit.wholeNumberValue!) % 97
            }
        }
        return remainder == 1
    }
}

private extension Character {
    /// A=10 ... Z=35, as used by the IBAN checksum
    nonisolated var letterValue: Int? {
        guard let ascii = asciiValue, (65...90).contains(ascii) else { return nil }
        return Int(ascii) - 55
    }
}
