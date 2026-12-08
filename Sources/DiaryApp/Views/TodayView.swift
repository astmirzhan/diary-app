import SwiftUI
import DiaryCore

struct TodayView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.todayKey).font(.title2.bold()).padding([.horizontal, .top], 16)
            if let note = model.todayNote, note.day == model.todayKey {
                NoteEditorView(note: note, showTrackers: true)
            } else {
                Spacer()
            }
            Divider()
            TrackersView().frame(height: 220)
        }
        .onAppear { model.loadToday() }
    }
}
