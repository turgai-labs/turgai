import Testing
import TurgaiMemory

@testable import TurgaiSpaces

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct MemoryPresentationTests {
    /// `/memory` shows what's remembered, with a button to forget each fact, one to turn memory off
    /// or on, and one to forget everything when anything is remembered.
    @Test
    func memoryIsShownWithItsButtons() {
        let fact = MemoryFact(
            id: MemoryFactID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
            relation: .livesIn,
            to: MemoryName("Haar, Germany")!,
            learned: Said(observation: ObservationID(), at: Date(timeIntervalSince1970: 1))
        )
        let remembered = Remembered([fact])
        #expect(MemoryPresentation.text(remembered, remembering: .on) == "Remembered:\nLives in: Haar, Germany")
        #expect(
            MemoryPresentation.actions(for: remembered, remembering: .on).map(\.command) == [
                "/forget-fact 00000000-0000-0000-0000-000000000001", "/memory-off", "/forget",
            ])
        #expect(
            MemoryPresentation.actions(for: remembered, remembering: .on).first?.label
                == "Forget Lives in: Haar, Germany")
        #expect(
            MemoryPresentation.text(Remembered([]), remembering: .off)
                == "Memory is off: nothing new is remembered.\nNothing is remembered.")
        #expect(MemoryPresentation.actions(for: Remembered([]), remembering: .off).map(\.label) == ["Turn memory on"])
    }
}
