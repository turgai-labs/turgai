import Testing

@testable import TurgaiObjects
@testable import TurgaiSpaces

/// An edit replaces what it quotes once, or everywhere it's asked to: found as written, or with
/// its lines' whitespace and indentation as the code has them.
struct CodeEditTests {
    let code = """
        actor Tea {
            var cups = 0

            func pour() {
                cups += 1
            }
        }
        """

    @Test func replacesWhatItQuotesOnce() throws {
        let edited = try CodeEdit(old: "var cups = 0", new: "var cups = 2").applied(to: code)
        #expect(edited.replaced == 1)
        #expect(edited.code.contains("    var cups = 2\n"))
    }

    @Test func refusesWhatIsThereMoreThanOnceUnlessAll() throws {
        #expect(throws: CodeEdit.Refused.found(2)) { try CodeEdit(old: "cups", new: "pots").applied(to: code) }
        let edited = try CodeEdit(old: "cups", new: "pots", all: true).applied(to: code)
        #expect(edited.replaced == 2)
        #expect(!edited.code.contains("cups"))
    }

    @Test func refusesWhatIsntThere() {
        #expect(throws: CodeEdit.Refused.notFound) { try CodeEdit(old: "var pots", new: "x").applied(to: code) }
        #expect(throws: CodeEdit.Refused.nothingQuoted) { try CodeEdit(old: "", new: "x").applied(to: code) }
        #expect(throws: CodeEdit.Refused.unchanged) { try CodeEdit(old: "cups", new: "cups").applied(to: code) }
    }

    /// Quoted without its indentation, or with other spaces, it's found as the code has it.
    @Test func findsLinesWhateverTheirIndentation() throws {
        let quoted = "func pour() {\n    cups += 1\n}"
        let edited = try CodeEdit(old: quoted, new: "func pour() {\n    cups += 2\n}").applied(to: code)
        #expect(edited.code.contains("\n    func pour() {\n        cups += 2\n    }\n"), "\(edited.code)")

        let spaced = try CodeEdit(old: "cups  +=   1", new: "cups += 3").applied(to: code)
        #expect(spaced.code.contains("\n        cups += 3\n"), "\(spaced.code)")
    }

    /// A quote that isn't there points at the lines most like it.
    @Test func showsTheClosestLines() {
        #expect(CodeEdit.closest(to: "var count = 0", in: code) == "    var cups = 0")
        #expect(CodeEdit.closest(to: "func pour() {\n    count += 1", in: code) == "    func pour() {\n        cups += 1")
        #expect(CodeEdit.closest(to: "zebra", in: code) == nil)
    }

    /// An edit shows where it changed the code, with a line around it.
    @Test func showsWhereItChanged() throws {
        let edited = try CodeEdit(old: "cups += 1", new: "cups += 2").applied(to: code).code
        #expect(CodeEdit.changed(from: code, to: edited) == "    func pour() {\n        cups += 2\n    }")
    }

    /// `mutating` on an object's method is refused as what it is for an actor, not as Swift says
    /// it for a class.
    @Test func mutatingIsSaidForAnActor() {
        let code = "actor Tea {\n    var cups = 0\n\n    mutating func pour() {\n        cups += 1\n    }\n}"
        #expect(throws: CodeProblem.self) { try Script(code: code, type: "Tea") }
        do {
            _ = try Script(code: code, type: "Tea")
        } catch {
            #expect(
                error.written(in: code)
                    == "`mutating` in `mutating func pour() {`: an actor's methods change its properties without it")
        }
    }

    /// Why a change to an object's code did nothing, as the agent reads it.
    @Test func refusalsSayWhatFailed() {
        #expect(
            CodeChangeRefused.quote(.unmade("tea"), .found(2), closest: nil).description
                == "tea isn't changed: `old_string` is in the code 2 times. Quote more of the code around it to say which, or set `replace_all`.")
        #expect(CodeChangeRefused.nothingWritten(.unmade("tea")).description == "tea isn't changed: the code written is empty.")
        #expect(CodeChangeRefused.hasCode(.unmade("tea")).description == "tea has code: edit_code changes it.")
    }
}
