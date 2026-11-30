import SwiftUI

/// What the coach remembers: view, correct, delete, or turn memory off. Inferred items are
/// marked so they're never mistaken for facts you gave.
struct MemoryView: View {
    @Environment(AIServices.self) private var ai
    @State private var model = MemoryModel()
    @State private var editing: MemoryItem?
    @State private var confirmDeleteAll = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { ai.coach.memoryEnabled },
                                     set: { on in
                                         Haptics.selection()
                                         Task { await model.setEnabled(on, using: ai) }
                                     })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remember between chats")
                        Text("Allergies, schedule, budget")
                            .textStyle(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("memory.toggle")
            }

            Section {
                content
            } header: {
                Text("Remembered")
            } footer: {
                if let message = model.message { Text(message) }
            }

            if !model.items.isEmpty {
                Section {
                    Button("Delete all memories", role: .destructive) {
                        Haptics.tap()
                        confirmDeleteAll = true
                    }
                        .accessibilityIdentifier("memory.deleteAll")
                }
            }
        }
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(using: ai) }
        .refreshable { await model.load(using: ai) }
        .sheet(item: $editing) { item in
            MemoryEditSheet(item: item) { value in
                Task { await model.update(item, value: value, using: ai) }
            }
            .formSheet()
        }
        .alert("Delete everything the coach remembers?", isPresented: $confirmDeleteAll) {
            Button("Delete all", role: .destructive) {
                Haptics.warning()
                Task { await model.deleteAll(using: ai) }
            }
            Button("Cancel", role: .cancel) { Haptics.tap() }
        } message: {
            Text("Your logs and plan stay as they are.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading where model.items.isEmpty:
            HStack(spacing: Space.xs) { ProgressView(); Text("Loading").foregroundStyle(.secondary) }
        case .offline where model.items.isEmpty:
            ContentUnavailableView("You're offline", systemImage: "wifi.slash",
                                   description: Text("Pull to refresh when you're back online."))
        case .failed(let message) where model.items.isEmpty:
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(message).foregroundStyle(.secondary)
                Button("Try again") {
                    Haptics.tap()
                    Task { await model.load(using: ai) }
                }
            }
        default:
            if model.items.isEmpty {
                ContentUnavailableView("Nothing remembered yet", systemImage: "brain",
                                       description: Text("Tell the coach about allergies or your schedule."))
                    .accessibilityIdentifier("memory.empty")
            } else {
                ForEach(model.items) { item in
                    Button {
                        Haptics.tap()
                        editing = item
                    } label: { MemoryRow(item: item) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                Haptics.warning()
                                Task { await model.delete(item, using: ai) }
                            }
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") {
                                Haptics.tap()
                                editing = item
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Haptics.warning()
                                Task { await model.delete(item, using: ai) }
                            }
                        }
                        .accessibilityHint("Opens it to edit. Swipe to delete.")
                }
            }
        }
    }
}

private struct MemoryRow: View {
    let item: MemoryItem

    private var detail: String {
        var parts = [item.categoryTitle, item.isInferred ? "Inferred, check it" : "You confirmed"]
        if let date = item.updatedAt ?? item.createdAt { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
        if let expires = item.expiresAt { parts.append("until \(expires.formatted(date: .abbreviated, time: .omitted))") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.value).foregroundStyle(.primary)
            Text(detail).textStyle(.footnote).foregroundStyle(item.isInferred ? Palette.attention : .secondary)
        }
        .frame(maxWidth: .infinity, minHeight: Size.minTouch, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct MemoryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: MemoryItem
    let onSave: @MainActor (String) -> Void
    @State private var value = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .bottom, spacing: Space.xs) {
                        TextField("What the coach should remember", text: $value, axis: .vertical)
                            .lineLimit(2...6)
                            .accessibilityIdentifier("memory.edit.field")
                        VoiceInputButton(text: $value)
                            .accessibilityIdentifier("memory.edit.mic")
                    }
                } header: {
                    Text(item.categoryTitle)
                } footer: {
                    Text("Saving marks it as confirmed by you.")
                }
            }
            .navigationTitle("Edit memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Haptics.tap()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Haptics.press()
                        onSave(value)
                        dismiss()
                    }
                        .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { value = item.value }
        }
    }
}
