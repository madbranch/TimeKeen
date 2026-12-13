import SwiftUI

struct TimeEntryCsvExport: Transferable, @unchecked Sendable {
    let timeEntries: [TimeEntry]
    
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { csvExport in
            csvExport.convertToData()
        }
        .suggestedFileName { csvExport in
            csvExport.suggestFileName()
        }
    }
    
    func suggestFileName() -> String? {
        guard let suggestion = timeEntries.suggestFileNameWithoutExtension() else {
            return nil
        }
        
        return suggestion + ".csv"
    }
    
    func convertToData() -> Data {
        var text = String(localized: "From,To,Excluded Intervals,Excluded Time,Time Worked,Notes") + "\n"
        let dateFormatter = ISO8601DateFormatter()
        
        for timeEntry in timeEntries {
            let from = dateFormatter.string(from: timeEntry.start)
            let to = dateFormatter.string(from: timeEntry.end)
            let numberOfBreaks = timeEntry.breaks.count
            let onBreak = Formatting.timeIntervalFormatter.string(from: timeEntry.onBreak) ?? ""
            let onTheClock = Formatting.timeIntervalFormatter.string(from: timeEntry.onTheClock) ?? ""
            let notes = timeEntry.notes.replacingOccurrences(of: "\"", with: "\"\"")
            text.append("\(from),\(to),\(numberOfBreaks),\(onBreak),\(onTheClock),\"\(notes)\"\n")
        }
        
        return Data(text.utf8)
    }
}
