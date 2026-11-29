import SwiftUI
import SwiftData
import UIKit
import FormCore

/// Saving, deleting and photographing the person's own recipes (`UserRecipe`). Saving never
/// waits for a photo: the recipe is stored first, the photo follows when it's ready.
@MainActor
enum RecipeBook {
    @discardableResult
    static func save(_ draft: RecipeDraft, source: UserRecipe.Source, isDemo: Bool, context: ModelContext) -> UserRecipe {
        let recipe = UserRecipe(draft, source: source, isDemo: isDemo)
        context.insert(recipe)
        try? context.save()
        return recipe
    }

    static func delete(_ recipe: UserRecipe, context: ModelContext) {
        RecipeImageStore.delete(recipe.imageFileName)
        RecipePhotoMaker.shared.forget(recipe.id)
        context.delete(recipe)
        try? context.save()
    }
}

/// Makes AI photos in the background, one task per recipe, so closing a sheet doesn't stop
/// them. `pending` drives the spinner on the art; a failure just leaves the illustration.
@MainActor
@Observable
final class RecipePhotoMaker {
    static let shared = RecipePhotoMaker()
    private(set) var pending: Set<UUID> = []
    private(set) var failed: Set<UUID> = []

    func make(for recipe: UserRecipe, ai: AIServices, context: ModelContext) {
        let id = recipe.id
        guard !pending.contains(id) else { return }
        let draft = recipe.draft
        // The container is Sendable; its main context is the one the views use.
        let container = context.container
        pending.insert(id)
        failed.remove(id)
        Task {
            defer { pending.remove(id) }
            do {
                let data = try await ai.recipeImage(for: draft)
                guard UIImage(data: data) != nil else { throw DirectAIFailure.badResponse }
                let name = try RecipeImageStore.save(data, for: id)
                let context = container.mainContext
                let match = try? context.fetch(FetchDescriptor<UserRecipe>(predicate: #Predicate { $0.id == id })).first
                if let match {
                    match.imageFileName = name
                    try? context.save()
                } else {
                    RecipeImageStore.delete(name) // deleted while the photo was being made
                }
            } catch {
                failed.insert(id)
            }
        }
    }

    func forget(_ id: UUID) {
        pending.remove(id)
        failed.remove(id)
    }
}

/// The recipe's AI photo with a small "AI image" label, or its `Food/` illustration while the
/// photo is being made, when there is none, or when it failed.
struct UserRecipeArt: View {
    let recipe: UserRecipe
    var size: CGFloat = 112
    var showsLabel = true

    var body: some View {
        let making = RecipePhotoMaker.shared.pending.contains(recipe.id)
        ZStack(alignment: .bottomLeading) {
            if let image = RecipePhotoCache.image(recipe.imageFileName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.well, style: .continuous))
                    .accessibilityHidden(true)
                if showsLabel { AIImageTag().padding(Space.xxs) }
            } else {
                FoodArt(category: FoodArtCategory(rawValue: recipe.draft.artKey), size: size)
                    .overlay {
                        if making {
                            ProgressView()
                                .padding(Space.xs)
                                .background(Circle().fill(Palette.surface.opacity(0.9)))
                                .accessibilityLabel("Making the photo")
                        }
                    }
            }
        }
        .frame(width: size, height: size)
    }
}

/// "AI image" on a photo the model made, so nobody mistakes it for the real dish.
struct AIImageTag: View {
    var body: some View {
        Label("AI image", systemImage: "sparkles")
            .labelStyle(.titleAndIcon)
            .textStyle(.caption)
            .foregroundStyle(.white)
            .padding(.horizontal, Space.xs).padding(.vertical, Space.xxs)
            .background(Capsule().fill(.black.opacity(0.55)))
            .accessibilityLabel("AI image, not a photo of your food")
    }
}

/// Decoded photos, so grid cells don't re-read files on every render.
@MainActor
enum RecipePhotoCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ fileName: String?) -> UIImage? {
        guard let fileName else { return nil }
        if let hit = cache.object(forKey: fileName as NSString) { return hit }
        guard let data = RecipeImageStore.data(fileName), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: fileName as NSString)
        return image
    }
}
