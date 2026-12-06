import SwiftUI
import DiaryCore

struct NewNoteView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NoteEditorView(note: model.newNote())
    }
}
