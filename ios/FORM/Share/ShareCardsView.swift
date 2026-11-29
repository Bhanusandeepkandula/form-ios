import SwiftUI
import PhotosUI
import UIKit

/// Shareable step posters, full screen on the deep (night) canvas: a Today / Overall glass toggle
/// and a round close button, a paging carousel of poster cards with small page dots, and a glass
/// Share capsule that sends the current card as a 1080 x 1800 px image. One card holds the
/// person's own photo; Share waits until they pick one.
///
/// Reusable: pass the numbers in (the Steps page uses `StepsShareSheet`, which loads them; a
/// weekly summary can pass its own). `nil` means still loading. Present with `fullScreenCover`.
///
/// Always drawn in the dark appearance on the theme's night canvas, which carries white text at
/// 4.5:1 or better on every theme.
struct ShareCardsView: View {
    let today: ShareStepsDay?
    let overall: ShareStepsTotal?
    let metric: Bool
    let isSample: Bool
    var initialMode: ShareCardsMode = .today

    var body: some View {
        ShareCardsContent(today: today, overall: overall, metric: metric, isSample: isSample, initialMode: initialMode)
            .tone(.night)
            .environment(\.colorScheme, .dark)
    }
}

/// Reads the tone and appearance set by `ShareCardsView`.
private struct ShareCardsContent: View {
    let today: ShareStepsDay?
    let overall: ShareStepsTotal?
    let metric: Bool
    let isSample: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var toggle
    @State private var mode: ShareCardsMode
    /// The card the carousel is on (moves while scrolling).
    @State private var page: Int? = 0
    /// The card the carousel came to rest on: dots, haptic and the shared image follow this one.
    @State private var settled = 0
    @State private var photo: UIImage?
    @State private var photoVersion = 0
    @State private var photoItem: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var photoFailed = false
    @State private var rendered: (key: RenderKey, image: Image)?

    private let designs = SharePosterDesign.all
    /// Ink on the white capsules (the page is dark, so `Palette.ink` would resolve light).
    private static var ink: Color { Color(hex: 0x0B0A1F) }

    init(today: ShareStepsDay?, overall: ShareStepsTotal?, metric: Bool, isSample: Bool, initialMode: ShareCardsMode) {
        self.today = today
        self.overall = overall
        self.metric = metric
        self.isSample = isSample
        _mode = State(initialValue: initialMode)
    }

    /// Everything the shared image depends on.
    private struct RenderKey: Equatable {
        var mode: ShareCardsMode
        var page: Int
        var photoVersion: Int
        var content: SharePosterContent?
        var metric: Bool
        var isSample: Bool
    }

    private var content: SharePosterContent? {
        switch mode {
        case .today: today.map { .today($0) }
        case .overall: overall.map { .overall($0) }
        }
    }

    private var key: RenderKey {
        RenderKey(mode: mode, page: settled, photoVersion: photoVersion, content: content, metric: metric, isSample: isSample)
    }

    var body: some View {
        VStack(spacing: Space.l) {
            topBar
            GeometryReader { proxy in
                carousel(in: proxy.size)
            }
            dots
            shareButton
        }
        .padding(.top, Space.xs)
        .padding(.bottom, Space.l)
        .background { tone.background.ignoresSafeArea() }
        .task(id: key) { render() }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
        .alert("That photo couldn't be used", isPresented: $photoFailed) {
            Button("OK", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Try another one.")
        }
        .accessibilityIdentifier("share.page")
    }

    // MARK: Top bar

    private var topBar: some View {
        ZStack {
            modeToggle
                .padding(.horizontal, Size.glassControl + Space.s)
            HStack {
                Spacer(minLength: 0)
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(tone.ink)
                        .frame(width: Size.glassControl, height: Size.glassControl)
                        .glassBackground(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("share.close")
            }
        }
        .padding(.horizontal, Space.gutter)
    }

    /// Today | Overall in one glass capsule; the chosen side is a white capsule with ink text.
    private var modeToggle: some View {
        HStack(spacing: 0) {
            ForEach(ShareCardsMode.allCases) { option in
                let selected = option == mode
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion)) { mode = option }
                } label: {
                    Text(option.title)
                        .textStyle(.headline)
                        .foregroundStyle(selected ? Self.ink : tone.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, Space.l)
                        .frame(minHeight: Size.minTouch)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.white)
                                    .matchedGeometryEffect(id: "selected", in: toggle)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("share.mode.\(option.rawValue)")
            }
        }
        .padding(Space.xxs)
        .glassBackground(Capsule())
    }

    // MARK: Carousel

    private func carousel(in size: CGSize) -> some View {
        let width = max(min(size.width * 0.85, size.height * 0.6), 1)
        let scale = width / SharePosterDesign.size.width
        let height = SharePosterDesign.size.height * scale
        return ScrollView(.horizontal) {
            LazyHStack(spacing: Space.m) {
                ForEach(designs.indices, id: \.self) { index in
                    card(designs[index], scale: scale)
                        .frame(width: width, height: height, alignment: .topLeading)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, max((size.width - width) / 2, 0), for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            if phase == .idle { settle(on: page ?? settled) }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func card(_ design: SharePosterDesign, scale: CGFloat) -> some View {
        if let content {
            SharePoster(design: design, content: content, metric: metric, isSample: isSample, photo: photo) {
                if design.takesPhoto { photoControl }
            }
            .scaleEffect(scale, anchor: .topLeading)
            // One element per card; on the photo card it also opens the picker.
            .accessibilityElement(children: .combine)
            .accessibilityLabel(PosterText.spoken(design, content, metric: metric)
                + (design.takesPhoto ? (photo == nil ? " Add photo." : " Change photo.") : ""))
            .accessibilityIdentifier("share.card.\(design.id)")
        } else {
            RoundedRectangle(cornerRadius: Radius.sheet * scale, style: .continuous)
                .fill(tone.well)
                .overlay { ProgressView().tint(tone.ink) }
                .frame(width: SharePosterDesign.size.width * scale, height: SharePosterDesign.size.height * scale)
                .accessibilityLabel("Loading your steps")
        }
    }

    /// "Add photo" over the empty frame, or an invisible button over the photo to change it.
    private var photoControl: some View {
        // A plain Button plus the photosPicker modifier: PhotosPicker's label closure is not
        // main-actor isolated, so it cannot use the app's text styles under Swift 6.
        Button {
            Haptics.tap()
            showsPhotoPicker = true
        } label: {
            if photo == nil {
                VStack(spacing: Space.s) {
                    Image(systemName: "camera.fill")
                        .font(.title)
                        .foregroundStyle(Color.white)
                    Text("Add photo")
                        .textStyle(.headline)
                        .foregroundStyle(Self.ink)
                        .padding(.horizontal, Space.l)
                        .frame(minHeight: Size.pill)
                        .background(Capsule().fill(Color.white))
                }
            } else {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .photosPicker(isPresented: $showsPhotoPicker, selection: $photoItem, matching: .images)
        .accessibilityLabel(photo == nil ? "Add photo" : "Change photo")
        .accessibilityIdentifier("share.photo")
    }

    // MARK: Dots and Share

    private var dots: some View {
        HStack(spacing: Space.xs) {
            ForEach(designs.indices, id: \.self) { index in
                Capsule()
                    .fill(index == settled ? tone.ink : tone.hairline)
                    .frame(width: index == settled ? 17 : 7, height: 7)
            }
        }
        .animation(Motion.resolve(Motion.tap, reduceMotion: reduceMotion), value: settled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Poster")
        .accessibilityValue("\(settled + 1) of \(designs.count), \(designs[settled].name)")
        .accessibilityAdjustableAction { direction in
            var next = settled
            switch direction {
            case .increment: next = min(settled + 1, designs.count - 1)
            case .decrement: next = max(settled - 1, 0)
            @unknown default: break
            }
            withAnimation(Motion.resolve(Motion.step, reduceMotion: reduceMotion)) { page = next }
            settle(on: next)
        }
        .accessibilityIdentifier("share.dots")
    }

    /// Glass capsule. Disabled while loading, without steps to show, or until the photo card has
    /// a photo.
    @ViewBuilder
    private var shareButton: some View {
        let label = Label("Share", systemImage: "square.and.arrow.up")
            .textStyle(.headline)
            .padding(.horizontal, Space.xl)
            .frame(minHeight: Size.pill)
            .glassBackground(Capsule())
        if let rendered, rendered.key == key, (page ?? settled) == settled {
            ShareLink(item: rendered.image, preview: SharePreview("My steps on FORM", image: rendered.image)) {
                label.foregroundStyle(tone.ink)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
            .accessibilityIdentifier("share.share")
        } else {
            label
                .foregroundStyle(tone.ink2)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityRemoveTraits(.isStaticText)
                .accessibilityHint(designs[settled].takesPhoto && photo == nil ? "Add a photo first" : "")
                .accessibilityIdentifier("share.share")
                .disabled(true)
        }
    }

    // MARK: Actions

    private func settle(on index: Int) {
        guard index != settled, designs.indices.contains(index) else { return }
        settled = index
        Haptics.selection()
    }

    /// The current card as an image for the share sheet, at 3x.
    private func render() {
        let design = designs[settled]
        guard let content, content.steps != nil, !(design.takesPhoto && photo == nil) else {
            rendered = nil
            return
        }
        let poster = SharePoster(design: design, content: content, metric: metric, isSample: isSample, photo: photo) {
            EmptyView()
        }
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3
        if let image = renderer.uiImage {
            rendered = (key: key, image: Image(uiImage: image))
        } else {
            rendered = nil
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            Haptics.error()
            photoFailed = true
            return
        }
        // Enough pixels for a 1080 px wide poster, without holding a 48 MP photo in memory.
        let longest = max(image.size.width, image.size.height)
        let factor = min(1, 1_600 / max(longest, 1))
        let target = CGSize(width: image.size.width * factor, height: image.size.height * factor)
        photo = image.preparingThumbnail(of: target) ?? image
        photoVersion += 1
    }
}
