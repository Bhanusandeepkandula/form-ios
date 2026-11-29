import SwiftUI
import UIKit

/// What a poster shows: one day, or everything since the person started using FORM.
enum ShareCardsMode: String, CaseIterable, Identifiable, Sendable {
    case today, overall
    var id: String { rawValue }
    var title: String { self == .today ? "Today" : "Overall" }
}

/// One day of steps for the Today posters. `nil` is missing data, drawn as a dash, never zero.
struct ShareStepsDay: Equatable, Sendable {
    var date: Date
    var steps: Double?
    var distanceMeters: Double?
    var activeKcal: Double?
    var floors: Double?
}

/// Everything since `since` for the Overall posters. `nil` is missing data.
struct ShareStepsTotal: Equatable, Sendable {
    var since: Date
    var steps: Double?
    var distanceMeters: Double?
}

/// The numbers on one poster, already chosen for its mode.
enum SharePosterContent: Equatable, Sendable {
    case today(ShareStepsDay)
    case overall(ShareStepsTotal)

    var steps: Double? {
        switch self {
        case .today(let day): day.steps
        case .overall(let total): total.steps
        }
    }
}

/// One poster design: oversized words in the top half, one of FORM's own illustrations in front
/// as a die-cut sticker (or the person's photo), and the numbers at the foot. Colours are fixed
/// so a shared poster looks the same on every theme. `text` reaches 4.5:1 on `background`.
struct SharePosterDesign: Identifiable, Sendable {
    let id: String
    let words: [String]
    /// An asset name, or nil for the card that holds the person's own photo.
    let art: String?
    let background: Color
    let wordColor: Color
    let text: Color
    let dot: Color

    /// Every poster is drawn at this size; the shared image is 3x (1080 x 1800 px).
    static var size: CGSize { CGSize(width: 360, height: 600) }

    var takesPhoto: Bool { art == nil }
    /// "Keep on moving", for VoiceOver.
    var name: String {
        let phrase = words.joined(separator: " ").lowercased()
        return phrase.prefix(1).uppercased() + phrase.dropFirst()
    }

    private static var cobalt: Color { Color(hex: 0x3124F6) }
    private static var cream: Color { Color(hex: 0xF6F4EE) }
    private static var coral: Color { Color(hex: 0xE8553D) }
    private static var volt: Color { Color(hex: 0xEEFF3A) }
    private static var ink: Color { Color(hex: 0x0B0A1F) }

    /// White on cobalt 7.7:1, ink on coral 5.4:1, ink on volt 17.6:1.
    static var all: [SharePosterDesign] {
        [
            SharePosterDesign(id: "keepMoving", words: ["KEEP", "ON", "MOVING"], art: "Articles/how-many-steps",
                              background: cobalt, wordColor: cream, text: .white, dot: volt),
            SharePosterDesign(id: "oneMoreStep", words: ["ONE", "MORE", "STEP"], art: "Articles/walk-after-meals",
                              background: coral, wordColor: cream, text: ink, dot: cream),
            SharePosterDesign(id: "inForm", words: ["IN", "FORM"], art: "Articles/strength-twice-a-week",
                              background: cobalt, wordColor: coral, text: .white, dot: volt),
            SharePosterDesign(id: "stepItUp", words: ["STEP", "IT", "UP"], art: "Articles/small-habits",
                              background: volt, wordColor: cobalt, text: ink, dot: cobalt),
            SharePosterDesign(id: "photo", words: ["OUT", "AND", "ABOUT"], art: nil,
                              background: cobalt, wordColor: Color.white.opacity(0.16), text: .white, dot: volt),
        ]
    }
}

/// The poster itself, drawn at a fixed 360 x 600 pt and the default text size so the screen and
/// the shared image (rendered at 3x, 1080 x 1800 px) match exactly. `accessory` sits on the art
/// area (the photo picker on screen); pass `EmptyView()` when rendering for sharing.
struct SharePoster<Accessory: View>: View {
    let design: SharePosterDesign
    let content: SharePosterContent
    let metric: Bool
    let isSample: Bool
    let photo: UIImage?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        ZStack(alignment: .top) {
            design.background
            PosterWords(words: design.words, color: design.wordColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    art
                    accessory
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, Space.xxl)
                .padding(.bottom, Space.s)
                // VoiceOver reads the card's summary (`PosterText.spoken`) instead.
                info.accessibilityHidden(true)
            }
            .padding(Space.l)
        }
        .frame(width: SharePosterDesign.size.width, height: SharePosterDesign.size.height)
        .clipShape(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
        .environment(\.dynamicTypeSize, .large)
    }

    // MARK: Art

    @ViewBuilder
    private var art: some View {
        if let name = design.art {
            PosterSticker(name: name)
                .padding(.horizontal, Space.xs)
                .accessibilityHidden(true)
        } else {
            let frame = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            Color.clear
                .aspectRatio(0.8, contentMode: .fit)
                .overlay {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                    } else {
                        frame.fill(Color.white.opacity(0.12))
                    }
                }
                .clipShape(frame)
                .overlay {
                    if photo != nil {
                        frame.strokeBorder(Color.white, lineWidth: 6)
                    } else {
                        frame.strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    }
                }
                .rotationEffect(.degrees(-4))
                .compositingGroup()
                .shadow(color: .black.opacity(photo == nil ? 0 : 0.28), radius: 10, y: 6)
                .accessibilityHidden(true)
        }
    }

    // MARK: Numbers

    private var info: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .today(let day) = content {
                Text(PosterText.dateLine(day.date))
                    .textStyle(.body)
                    .padding(.bottom, Space.xxs)
            }
            Numeral(value: content.steps.map { Format.number($0) } ?? Format.missing, style: .numeralHero, color: design.text)
            Text("Steps")
                .textStyle(.sectionTitle)
                .padding(.bottom, Space.m)
            switch content {
            case .today(let day):
                HStack(alignment: .top, spacing: Space.l) {
                    let distance = day.distanceMeters.map { distanceValue($0, decimals: 2) }
                    stat(distance, unit: distanceUnit, label: "Distance")
                    stat(day.activeKcal.map { Format.number($0) }, unit: "kcal", label: "Active energy")
                    stat(day.floors.map { Format.number($0) }, unit: nil, label: "Floors")
                }
            case .overall(let total):
                Text(PosterText.sinceLine(total, metric: metric))
                    .textStyle(.body)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .center) {
                if isSample {
                    Text("Sample data").textStyle(.footnote)
                }
                Spacer(minLength: Space.s)
                PosterWordmark(color: design.text, dot: design.dot)
            }
            .padding(.top, Space.l)
        }
        .foregroundStyle(design.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func stat(_ value: String?, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Numeral(value: value ?? Format.missing, unit: value == nil ? nil : unit, style: .numeralMedium, color: design.text)
            Text(label).textStyle(.footnote)
        }
    }

    private var distanceUnit: String { metric ? "km" : "mi" }

    private func distanceValue(_ metres: Double, decimals: Int) -> String {
        Format.number(metric ? metres / 1_000 : metres / 1_609.344, decimals: decimals)
    }
}

/// The poster's lines of text, shared by the poster and its VoiceOver summary.
enum PosterText {
    /// "Sun, 29 Nov ’26".
    static func dateLine(_ date: Date) -> String {
        let weekday = date.formatted(.dateTime.weekday(.abbreviated))
        let day = date.formatted(.dateTime.day())
        let month = date.formatted(.dateTime.month(.abbreviated))
        let year = date.formatted(.dateTime.year(.twoDigits))
        return "\(weekday), \(day) \(month) ’\(year)"
    }

    /// "312.4 km with FORM since Nov 25, 2026", or without the distance when Health has none.
    static func sinceLine(_ total: ShareStepsTotal, metric: Bool) -> String {
        let since = total.since.formatted(.dateTime.month(.abbreviated).day().year())
        guard let metres = total.distanceMeters else { return "With FORM since \(since)" }
        let value = Format.number(metric ? metres / 1_000 : metres / 1_609.344, decimals: 1)
        return "\(value) \(metric ? "km" : "mi") with FORM since \(since)"
    }

    /// What VoiceOver reads for the whole poster.
    static func spoken(_ design: SharePosterDesign, _ content: SharePosterContent, metric: Bool) -> String {
        let unit = metric ? "kilometres" : "miles"
        func distance(_ metres: Double?, decimals: Int) -> String {
            metres.map { "\(Format.number(metric ? $0 / 1_000 : $0 / 1_609.344, decimals: decimals)) \(unit)" } ?? "no data"
        }
        let steps = content.steps.map { "\(Format.number($0)) steps" } ?? "No steps yet"
        switch content {
        case .today(let day):
            let kcal = day.activeKcal.map { "\(Format.number($0)) kilocalories" } ?? "no data"
            let floors = day.floors.map { Format.number($0) } ?? "no data"
            return "\(design.name) poster. \(day.date.formatted(date: .complete, time: .omitted)). \(steps). "
                + "Distance \(distance(day.distanceMeters, decimals: 2)). Active energy \(kcal). Floors \(floors)."
        case .overall(let total):
            return "\(design.name) poster. \(steps). \(sinceLine(total, metric: metric))."
        }
    }
}

// MARK: - Parts

/// The oversized background words: Space Grotesk Bold, each line as wide as the poster (up to a
/// cap height of about 119 pt), stacked by their capital letters with an 8 pt gap. Measured with
/// UIKit so the lines land the same on screen and in the shared image.
private struct PosterWords: View {
    let words: [String]
    let color: Color

    private static var inset: CGFloat { Space.m }
    private static var top: CGFloat { Space.m }
    private static var gap: CGFloat { Space.xs }
    private static var maxSize: CGFloat { 170 }

    var body: some View {
        let lines = Self.layout(words, width: SharePosterDesign.size.width - 2 * Self.inset)
        ZStack(alignment: .topLeading) {
            ForEach(lines.indices, id: \.self) { i in
                Text(words[i])
                    .font(.custom(FormFont.bold, fixedSize: lines[i].size))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: Self.inset, y: lines[i].y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// Point size and top offset of each line.
    private static func layout(_ words: [String], width: CGFloat) -> [(size: CGFloat, y: CGFloat)] {
        let probe = UIFont(name: FormFont.bold, size: 100) ?? .systemFont(ofSize: 100, weight: .bold)
        var capTop = top
        var lines: [(size: CGFloat, y: CGFloat)] = []
        for word in words {
            let measured = (word as NSString).size(withAttributes: [.font: probe]).width
            let size = min(maxSize, 100 * width / max(measured, 1))
            let font = probe.withSize(size)
            // Text draws its first baseline one ascender below its top edge.
            lines.append((size, capTop - (font.ascender - font.capHeight)))
            capTop += font.capHeight + gap
        }
        return lines
    }
}

/// An illustration as a die-cut sticker: the art drawn eight times as a white silhouette around
/// itself (the outline), then the art on top, with a soft shadow.
private struct PosterSticker: View {
    let name: String
    private static var stroke: CGFloat { 5 }

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let angle = Double(i) * .pi / 4
                Image(name)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .offset(x: cos(angle) * Self.stroke, y: sin(angle) * Self.stroke)
            }
            Image(name)
                .resizable()
                .scaledToFit()
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.22), radius: 8, y: 5)
    }
}

/// "form." with the accent dot as the full stop, as on the launch screen.
private struct PosterWordmark: View {
    let color: Color
    let dot: Color
    private static var size: CGFloat { 26 }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            Text("form")
                .font(.custom(FormFont.bold, fixedSize: Self.size))
                .foregroundStyle(color)
            Circle()
                .fill(dot)
                .frame(width: Self.size * 0.19, height: Self.size * 0.19)
                .padding(.leading, Self.size * 0.04)
                .alignmentGuide(.lastTextBaseline) { $0[.bottom] }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("FORM")
    }
}
