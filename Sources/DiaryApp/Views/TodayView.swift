import SwiftUI
import DiaryCore

struct TodayView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let note = model.todayNote, note.day == model.todayKey {
                NoteEditorView(note: note, showTrackers: true)
            } else {
                Spacer()
            }
            TrackersView()
                .frame(height: 230)
                .card()
                .frame(maxWidth: Theme.readingWidth)
                .padding(.horizontal, 32)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .onAppear { model.loadToday() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today").font(.callout).foregroundStyle(Theme.accent)
            Text(DayTitle.long(model.todayKey))
                .font(Theme.serif(30))
                .foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: Theme.readingWidth, alignment: .leading)
        .padding(.horizontal, 32)
        .padding(.top, 28)
        .frame(maxWidth: .infinity)
    }
}

/// Turns a `yyyy-MM-dd` day key into a readable title; unknown text is shown as is.
enum DayTitle {
    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func long(_ key: String) -> String {
        guard let date = parser.date(from: key) else { return key }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    static func short(_ key: String) -> String {
        guard let date = parser.date(from: key) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}
