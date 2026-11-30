import SwiftUI

/// Every chat with the coach on this iPhone, newest first: tap to open, swipe or long-press to
/// rename or delete, search by title and text.
struct CoachChatsView: View {
    let store: CoachChatStore
    var onOpen: (UUID) -> Void
    var onDelete: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// Each chat's full text, read in the background for search.
    @State private var texts: [UUID: String] = [:]
    @State private var renaming: CoachChat?
    @State private var renameText = ""
    @State private var deleting: CoachChat?
    @FocusState private var searchFocused: Bool

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [CoachChat] {
        let q = trimmedQuery
        guard !q.isEmpty else { return store.chats }
        return store.chats.filter { chat in
            chat.title.localizedCaseInsensitiveContains(q) || chat.preview.localizedCaseInsensitiveContains(q)
                || (texts[chat.id]?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        List {
            if store.chats.isEmpty {
                ContentUnavailableView("No chats yet", systemImage: "bubble.left.and.bubble.right",
                                       description: Text("Chats with your coach are kept on this iPhone."))
                    .accessibilityIdentifier("coach.chats.empty")
            } else if results.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
            } else {
                ForEach(results) { chat in
                    row(chat)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: Space.s) {
            if !store.chats.isEmpty {
                searchField
                    .padding(.horizontal, Space.gutter)
                    .padding(.top, Space.xs)
            }
        }
        .navigationTitle("Chats")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.chats.map(\.updatedAt)) { texts = await store.searchTexts() }
        .alert("Rename chat", isPresented: isPresented($renaming), presenting: renaming) { chat in
            TextField("Title", text: $renameText)
                .accessibilityIdentifier("coach.chats.renameField")
            Button("Save") {
                Haptics.press()
                store.rename(chat.id, to: renameText)
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        }
        .alert("Delete this chat?", isPresented: isPresented($deleting),
                            presenting: deleting) { chat in
            Button("Delete chat", role: .destructive) {
                Haptics.warning()
                onDelete(chat.id)
            }
            .accessibilityIdentifier("coach.chats.delete.confirm")
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: { _ in
            Text("It's removed from this iPhone.")
        }
    }

    private func row(_ chat: CoachChat) -> some View {
        Button {
            Haptics.selection()
            onOpen(chat.id)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(chat.title)
                        .textStyle(.headline)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: Space.xs)
                    Text(chat.updatedAt.formatted(.relative(presentation: .named)))
                        .textStyle(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                if !chat.preview.isEmpty {
                    Text(chat.preview)
                        .textStyle(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, Space.xxs)
            .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chat.id == store.currentID ? .isSelected : [])
        .accessibilityHint("Opens this chat")
        .accessibilityIdentifier("coach.chats.row")
        // No destructive role here: it would slide the row out before the confirmation.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") {
                Haptics.tap()
                deleting = chat
            }
            .tint(.red)
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                Haptics.tap()
                renameText = chat.title
                renaming = chat
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                Haptics.tap()
                deleting = chat
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)
            TextField("Search chats", text: $query)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("coach.chats.search")
            if !query.isEmpty {
                Button {
                    Haptics.tap()
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: Size.minTouch, height: Size.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                VoiceInputButton(text: $query)
                    .accessibilityIdentifier("coach.chats.mic")
            }
        }
        .padding(.leading, Space.m)
        .frame(minHeight: 56)
        .background(RoundedRectangle(cornerRadius: Radius.well, style: .continuous).fill(Palette.surface))
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
    }

    private func isPresented(_ item: Binding<CoachChat?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}
