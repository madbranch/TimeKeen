import Foundation
import SwiftUI
import AppIntents

enum WorkAction: String, AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Work Action")
    
    static let caseDisplayRepresentations: [Self : DisplayRepresentation] = [
        .clockIn: "Clock In",
        .clockOut: "Clock Out"
    ]
    
    case clockIn
    case clockOut
}

@Observable class QuickActionProvider {
    var quickAction: WorkAction?
}
