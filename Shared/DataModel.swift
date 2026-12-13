import SwiftUI
import SwiftData

struct DataModel {
    @available(*, unavailable) private init() {}

    // Completed entries already deduct their breaks. Only a paused clock needs
    // a new entry, ending at the saved pause time with no further rounding.
    static func migrateLegacyBreaks(in container: ModelContainer, userDefaults: UserDefaults) throws {
        let key = SharedData.Keys.hasMigratedLegacyBreaks.rawValue
        guard !userDefaults.bool(forKey: key) else { return }

        if userDefaults.clockInState == .clockedInTakingABreak {
            guard let start = userDefaults.clockInDate,
                  let end = userDefaults.breakStart, end > start else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let breaks = userDefaults.breaks
            guard breaks != nil || userDefaults.object(forKey: SharedData.Keys.breaks.rawValue) == nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let notes = userDefaults.notes ?? ""
            let context = ModelContext(container)
            // The app could have quit between saving SwiftData and clearing defaults.
            let matches = try context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate {
                $0.start == start && $0.end == end && $0.notes == notes
            }))
            let priorBreaks = (breaks ?? []).sorted { $0.start < $1.start }
            let alreadySaved = matches.contains { entry in
                entry.breaks.sorted { $0.start < $1.start }.elementsEqual(priorBreaks) {
                    $0.start == $1.start && $0.end == $1.end
                }
            }
            if !alreadySaved {
                let entry = TimeEntry(from: start, to: end, notes: notes)
                entry.breaks = priorBreaks
                context.insert(entry)
                try context.save()
            }

            userDefaults.clockInState = .clockedOut
            userDefaults.clockInDate = nil
            userDefaults.breakStart = nil
            userDefaults.breaks = nil
            userDefaults.notes = nil
        }
        userDefaults.set(true, forKey: key)
    }
    
    static func createModelContainer() -> ModelContainer {
        var inMemory = false
        
#if DEBUG
        if CommandLine.arguments.contains("enable-testing") {
            inMemory = true
            if let userDefaults = SharedData.userDefaults  {
                SharedData.Keys.allCases.forEach { userDefaults.removeObject(forKey: $0.rawValue)}
            }
        }
#endif
        
        do {
            return try ModelContainer(for: TimeEntry.self, BreakEntry.self, TimeCategory.self, configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory))
        } catch {
            fatalError("Failed to configure SwiftData container.")
        }
    }
}
