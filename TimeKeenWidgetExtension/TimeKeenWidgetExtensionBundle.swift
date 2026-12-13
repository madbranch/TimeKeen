//
//  TimeKeenWidgetExtensionBundle.swift
//  TimeKeenWidgetExtension
//
//  Created by Adam Labranche on 2024-11-02.
//

import WidgetKit
import SwiftUI

@main
struct TimeKeenWidgetExtensionBundle: WidgetBundle {
    var body: some Widget {
        TimeKeenWidgetExtension()
        ClockControl()
    }
}

private struct ClockControl: ControlWidget {
    private struct Provider: ControlValueProvider {
        var previewValue: ClockControlValue { .preview }

        func currentValue() async throws -> ClockControlValue {
            try ClockControlValue(snapshot: TimeClockActionService().loadSnapshot(now: .now))
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ClockControlValue.kind, provider: Provider()) { value in
            ControlWidgetButton(action: ClockControlIntent(value)) {
                if value.action == .clockIn {
                    Label("Clock In", systemImage: "play.fill")
                } else {
                    Label("Clock Out", systemImage: "stop.fill")
                }
            }
        }
        .displayName("Time Clock")
        .description("Clock in or out of your current session.")
    }
}
