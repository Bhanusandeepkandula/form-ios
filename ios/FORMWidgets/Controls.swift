import SwiftUI
import WidgetKit
import AppIntents

// Control Center, Lock Screen and Action button controls (iOS 18).

struct LogWaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.form.control.water") {
            ControlWidgetButton(action: AddWaterIntent(ml: 250)) {
                Label("Log water", systemImage: "drop.fill")
                    .controlWidgetActionHint("Add 250 ml")
            }
        }
        .displayName("Log water")
        .description("Adds 250 ml to today without opening FORM.")
    }
}

struct LogFoodControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.form.control.food") {
            ControlWidgetButton(action: LogFoodIntent()) {
                Label("Log food", systemImage: "fork.knife")
                    .controlWidgetActionHint("Log what you ate")
            }
        }
        .displayName("Log food")
        .description("Opens FORM to log a meal.")
    }
}

struct StartWalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.form.control.walk") {
            ControlWidgetButton(action: StartWalkIntent()) {
                Label("Start walk", systemImage: "figure.walk")
                    .controlWidgetActionHint("Start a walk")
            }
        }
        .displayName("Start walk")
        .description("Opens FORM and starts a walk with a Live Activity.")
    }
}
