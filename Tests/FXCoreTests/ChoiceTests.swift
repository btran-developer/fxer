import FXCore
import Testing

@Suite struct ChoiceTests {
    private let a = Choice.Option(id: "a", name: "Aye"), b = Choice.Option(id: "b", name: "Bee")

    @Test func theFirstIsUsedUntilOneIsChosen() {
        let choice = Choice(found: [a, b], chosen: nil)
        #expect(choice.used == a && choice.picked == "a" && !choice.isMissing && choice.words == nil && choice.options == [a, b])
    }

    @Test func theChosenOneIsUsed() {
        let choice = Choice(found: [a, b], chosen: b)
        #expect(choice.used == b && choice.picked == "b" && choice.words == nil && choice.options == [a, b])
    }

    @Test func aMissingOneStaysTheChoice() {
        let choice = Choice(found: [a], chosen: b)
        #expect(choice.used == a && choice.picked == "b" && choice.options == [b, a])
        #expect(choice.words == "Bee wasn’t found, so Aye is used until it is back.")
    }

    @Test func nothingIsThere() {
        #expect(Choice(found: [], chosen: b).words == "Bee wasn’t found." && Choice(found: [], chosen: b).used == nil)
        #expect(Choice(found: [], chosen: nil).picked == "" && Choice(found: [], chosen: nil).words == nil)
    }
}
