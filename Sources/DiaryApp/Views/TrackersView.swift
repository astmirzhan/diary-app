import SwiftUI
import Charts
import DiaryCore

struct TrackersView: View {
    @EnvironmentObject var model: AppModel
    @State private var range: Picked = .week

    enum Picked: String, CaseIterable { case week = "Week", month = "Month", year = "Year"
        var value: TrackerRange { self == .week ? .week : self == .month ? .month : .year }
    }

    var body: some View {
        let points = TrackerSeries.points(from: model.notes, range: range.value, endingOn: AppModel.todayKey())
        VStack(spacing: 8) {
            Picker("Range", selection: $range) {
                ForEach(Picked.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 240)
            HStack(spacing: 16) {
                chart("Weight", points.compactMap { p in p.weight.map { (p.day, $0) } })
                chart("Mood", points.compactMap { p in p.mood.map { (p.day, Double($0)) } })
            }
        }
        .padding(16)
    }

    private func chart(_ title: String, _ data: [(String, Double)]) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(Theme.muted)
            Chart(data, id: \.0) { item in
                LineMark(x: .value("Day", item.0), y: .value(title, item.1))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Theme.accent)
                PointMark(x: .value("Day", item.0), y: .value(title, item.1))
                    .foregroundStyle(Theme.accent)
                    .symbolSize(24)
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
        }
    }
}
