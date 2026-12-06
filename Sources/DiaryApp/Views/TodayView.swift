import SwiftUI
import DiaryCore

struct TodayView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AppModel.todayKey()).font(.title2.bold()).padding([.horizontal, .top], 16)
            NoteEditorView(note: model.today(), showTrackers: true)
            Divider()
            TrackersView().frame(height: 220)
        }
    }
}
