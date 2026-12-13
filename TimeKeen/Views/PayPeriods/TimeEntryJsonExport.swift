import SwiftUI

struct TimeEntryJsonExport: Transferable, @unchecked Sendable {
    let timeEntries: [TimeEntry]
    
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { jsonExport in
            try jsonExport.convertToData()
        }
        .suggestedFileName { jsonExport in
            jsonExport.suggestFileName()
        }
    }
    
    func convertToData() throws -> Data {
        try JSONEncoder().encode(timeEntries)
    }

    func suggestFileName() -> String? {
        guard let suggestion = timeEntries.suggestFileNameWithoutExtension() else {
            return nil
        }
        
        return suggestion + ".json"
    }
}
