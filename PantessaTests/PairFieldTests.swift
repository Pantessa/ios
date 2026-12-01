import Testing
@testable import Pantessa

/// The pair field. Its text is clear and the cells draw `PairCode.display`, so
/// the field's own text is re-written only when `needsRewrite` says so. Re-writing
/// it on every key ("a" to "A") dropped the next keystroke ("abcd2" read "ACD2").
/// These feed the field the way a fast typist or a paste would.
@Suite struct PairFieldTests {
    /// The field's text after each arrival: appended as typed, re-written only
    /// when `needsRewrite` asks, exactly as `PairView.codeChanged` does.
    private func feed(_ chunks: [String]) -> (field: String, rewrites: Int) {
        var field = ""
        var rewrites = 0
        for chunk in chunks {
            field += chunk
            if PairCode.needsRewrite(field) {
                field = PairCode.display(field)
                rewrites += 1
            }
        }
        return (field, rewrites)
    }

    @Test func characterByCharacterIsNeverRewritten() {
        let typed = feed("abcd2".map(String.init))
        #expect(typed.rewrites == 0, "plain typing never re-writes the field under the keyboard")
        #expect(PairCode.display(typed.field) == "ABCD-2")
        #expect(PairCode.display(feed("abcd2345".map(String.init)).field) == "ABCD-2345")
    }

    @Test(arguments: [
        ["ab", "cd2"], ["a", "bcd2"], ["abcd", "2"], ["abc", "d", "2"], ["abcd2"], ["ABCD-", "2"],
    ])
    func inBursts(_ chunks: [String]) {
        let typed = feed(chunks)
        #expect(typed.rewrites == 0)
        #expect(PairCode.display(typed.field) == "ABCD-2")
    }

    @Test func strayCharactersAndOverflowAreTrimmed() {
        #expect(PairCode.display(feed(["abcd-23", "45xyz"]).field) == "ABCD-2345", "never more than 8")
        #expect(feed(["abcd-23", "45xyz"]).rewrites == 1)
        #expect(PairCode.display(feed(["ab0", "c"]).field) == "ABC", "a 0 is dropped as it arrives")
        #expect(PairCode.needsRewrite("ab cd"))
    }

    @Test(arguments: ["", "a", "abcd", "ABCD-2", "abcd2345", "ABCD-2345"])
    func aValidCodeIsLeftAlone(_ text: String) {
        #expect(!PairCode.needsRewrite(text))
    }
}
