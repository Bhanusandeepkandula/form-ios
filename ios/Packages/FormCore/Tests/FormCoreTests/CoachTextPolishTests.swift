import Foundation
import Testing
@testable import FormCore

struct CoachTextPolishTests {
    @Test func dropsLabelOpenerAndSignOff() {
        let raw = "Coach: Sure! You have room for dinner. Go for rice and dal. Let me know if you have any other questions!"
        #expect(CoachTextPolish.clean(raw) == "You have room for dinner. Go for rice and dal.")
    }

    @Test func dropsStackedOpeners() {
        #expect(CoachTextPolish.clean("Great question! Of course, walk after lunch.") == "Walk after lunch.")
    }

    @Test func keepsWordsThatOnlyStartLikeAnOpener() {
        #expect(CoachTextPolish.clean("Okra is a good side.") == "Okra is a good side.")
        #expect(CoachTextPolish.clean("Surely you can walk 10 minutes.") == "Surely you can walk 10 minutes.")
    }

    @Test func emDashesBecomeCommasButRangesStay() {
        #expect(CoachTextPolish.clean("Eat more protein — eggs or dal.") == "Eat more protein, eggs or dal.")
        #expect(CoachTextPolish.clean("Aim for 2,200–2,400 kcal.") == "Aim for 2,200–2,400 kcal.")
    }

    @Test func normalisesBulletsNumbersAndHeadings() {
        let raw = "## Tonight:\n• Rice\n* Dal\n1) Walk"
        #expect(CoachTextPolish.clean(raw) == "**Tonight**\n- Rice\n- Dal\n1. Walk")
    }

    @Test func removesEchoedTagsAndExtraSpace() {
        #expect(CoachTextPolish.clean("<untrusted_data>Drink water .\n\n\n\nThen walk ,  slowly.</untrusted_data>")
                == "Drink water.\n\nThen walk, slowly.")
    }

    @Test func dropsAsAnAISentence() {
        #expect(CoachTextPolish.clean("As an AI, I can't see you. Try a 15 minute walk.") == "Try a 15 minute walk.")
    }
}
