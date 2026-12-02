import SwiftUI
import WidgetKit

@main
struct DDLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        DDLiveActivityWidget()
        // 12.4.1: Control Center and Lock Screen controls (DDControls.swift).
        DDPlayControl()
        DDDailyControl()
        DDEndlessControl()
        DDReaperControl()
    }
}
