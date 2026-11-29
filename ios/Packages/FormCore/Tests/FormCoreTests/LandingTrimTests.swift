import Testing
@testable import FormCore

@Suite("Landing trim")
struct LandingTrimTests {
    @Test func shortListShowsThreeAndCountsTheRest() {
        let out = LandingTrim.preview([1, 2, 3, 4, 5], expanded: false)
        #expect(out.visible == [1, 2, 3])
        #expect(out.hidden == 2)
    }

    @Test func expandedShowsEverything() {
        let out = LandingTrim.preview([1, 2, 3, 4, 5], expanded: true)
        #expect(out.visible == [1, 2, 3, 4, 5])
        #expect(out.hidden == 0)
    }

    @Test func shortListsAreUntouched() {
        #expect(LandingTrim.preview([1, 2], expanded: false).visible == [1, 2])
        #expect(LandingTrim.preview([Int](), expanded: false).hidden == 0)
        #expect(LandingTrim.preview([1, 2], limit: -1, expanded: false).visible.isEmpty)
    }

    @Test func wordCountIgnoresExtraSpaces() {
        #expect(LandingTrim.wordCount("  Hit   protein  today ") == 3)
        #expect(LandingTrim.wordCount("") == 0)
        #expect(LandingTrim.fits("Stop for chest pain or fainting"))
        #expect(!LandingTrim.fits("Walking and gentle mobility until a clinician clears you"))
    }

    @Test(arguments: [TrainingNote.notCleared, .restricted, .fewerDaysAvailable, .injuryAdjusted,
                      .checkEquipmentRatings, .startLight, .buildingTowardTarget, .targetReached])
    func shortNotesFitALanding(_ note: TrainingNote) {
        #expect(LandingTrim.fits(note.shortMessage))
        #expect(!note.shortMessage.contains(":"))
    }

    @Test func onlyClinicianNotesAreSafety() {
        #expect(TrainingNote.notCleared.isSafety)
        #expect(TrainingNote.restricted.isSafety)
        #expect(!TrainingNote.injuryAdjusted.isSafety)
    }
}
