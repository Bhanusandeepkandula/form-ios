import SwiftUI

/// Pull-up fun facts (V4_BRIEF §3.2): push past the end of a screen and one short, true,
/// kind fact appears under the content.
enum FunFactTopic: String, CaseIterable, Sendable {
    case steps, water, food, exercise, sleep, coach, you, general

    var facts: [String] {
        switch self {
        case .steps: [
            "Your feet hold a quarter of all your bones. Today they all showed up.",
            "The 10,000 steps goal began as a 1960s pedometer slogan, not a lab result. Any walk counts.",
            "A short walk after a meal helps your body handle the sugar from it.",
            "Swinging your arms while you walk saves energy. Your shoulders are on the team.",
            "Walk next to someone and you tend to fall into step without trying.",
            "A brisk walk counts as moderate exercise. No special kit required.",
            "Stairs take far more effort than the flat. Every flight is a small win.",
            "Most people stroll at around 5 km an hour. Errands count.",
            "Your step count comes from motion sensors, so a bumpy bus ride can sneak in a few.",
            "Pacing during a phone call counts as walking. Call someone nice."
        ]
        case .water: [
            "Water makes up more than half of an adult body.",
            "Food gives you roughly a fifth of your water. Soup is quietly helping.",
            "Tea and coffee count toward your fluids. Their diuretic effect is mild.",
            "Cucumbers are about 95 % water. Crunchy hydration.",
            "Pale straw coloured pee is a handy hydration check.",
            "You lose water just by breathing. On cold days you can see it.",
            "Your kidneys filter about 180 litres of blood plasma a day, then keep most of it.",
            "Heat and exercise raise how much water you need. Your bottle can take the hint.",
            "Thirst is your body's polite reminder, not an emergency.",
            "Your brain is mostly water. Sip, think, repeat."
        ]
        case .food: [
            "Protein keeps you full longer than the same energy from most carbs or fat.",
            "Frozen vegetables are frozen soon after picking, so they keep their nutrients well.",
            "Fibre feeds the helpful bacteria in your gut. Lentils are basically a party invite.",
            "Beans and lentils bring protein and fibre in the same spoonful.",
            "Your taste cells renew every couple of weeks, so new foods get fresh chances.",
            "Fullness signals take a while to reach your brain. Slower bites give them time.",
            "Curd and yogurt bring calcium and protein together.",
            "Spices add a lot of flavour for very little energy.",
            "A colourful plate usually means a wider mix of nutrients.",
            "Peanuts are legumes, cousins of lentils, not true nuts."
        ]
        case .exercise: [
            "Muscles grow while you recover, not during the set. Rest days are training days.",
            "Strength training helps keep your bones strong too.",
            "Your heart is a muscle, and cardio trains it like any other.",
            "Soreness a day or two after training has a name, DOMS. It fades.",
            "Warm muscles move more freely, which is why a warm-up helps.",
            "The WHO suggests at least 150 active minutes a week. That's about 20 a day.",
            "Two strength sessions a week is the WHO baseline for adults.",
            "Short bursts of movement add up across the day. They all count.",
            "The lowering half of a lift does real work. Take it slow.",
            "You have more than 600 muscles. Pick a few for today."
        ]
        case .sleep: [
            "Most adults need 7 hours of sleep or more a night.",
            "Sleep runs in cycles of roughly 90 minutes, from light to deep to dreaming.",
            "Your muscles go slack in REM sleep, so you don't act out your dreams.",
            "Your brain files memories while you sleep. Tonight counts as study time.",
            "A cool, dark room makes falling asleep easier.",
            "Caffeine lingers for hours, so an afternoon coffee can still be up at bedtime.",
            "Morning daylight helps set your body clock for the night ahead.",
            "Deep sleep is when your body releases most of its growth hormone.",
            "Sea otters hold paws while they sleep so they don't drift apart.",
            "Giraffes get by on a few hours of sleep, mostly in short naps."
        ]
        case .coach: [
            "Small, specific goals are easier to keep than big vague ones.",
            "Deciding when and where you'll do something makes you more likely to do it.",
            "Missing one day doesn't reset a habit. Just pick it up tomorrow.",
            "Habits stick better when they ride on an existing routine.",
            "Progress is rarely a straight line. Weekly averages tell the truer story.",
            "Daily weight can swing a kilo or more from water alone.",
            "Being kind to yourself after a slip makes getting back on track easier.",
            "Sleep, food and movement all talk to each other. Change one and the others notice.",
            "Your coach can be wrong. Push back, it enjoys a good debate.",
            "Noticing small wins keeps motivation going."
        ]
        case .you: [
            "Your heart beats around 100,000 times a day, no reminders needed.",
            "You're about a centimetre taller in the morning than at night.",
            "Your fingerprints are unique, even if you have an identical twin.",
            "Your body makes millions of new red blood cells every second.",
            "Your stomach renews its lining every few days.",
            "Laid end to end, your blood vessels would circle the Earth twice.",
            "Humans are some of the best long-distance runners in the animal kingdom.",
            "You blink thousands of times a day. Tiny rests, all day long.",
            "Your outer layer of skin renews itself about once a month.",
            "Nobody has ever been you before. Nice work so far."
        ]
        case .general: [
            "Bananas are berries. Strawberries are not.",
            "Octopuses have three hearts.",
            "A day on Venus is longer than its year.",
            "Wombats leave cube-shaped droppings.",
            "Sea otters have the densest fur of any animal.",
            "The Eiffel Tower grows a little taller in summer as the iron expands.",
            "Honey found in ancient Egyptian tombs was still edible.",
            "Koalas sleep for most of the day.",
            "Peanuts aren't nuts. They're legumes.",
            "You made it to the bottom. Here's your fact."
        ]
        }
    }
}

extension View {
    /// Reveals a fun fact when the person pushes past the end of this vertical scroll view.
    /// Text colour follows the `surfaceTone` in effect where the modifier is applied, so apply
    /// it outside the scroll view and set the tone of the surface behind the content's end.
    func funFactFooter(_ topic: FunFactTopic) -> some View {
        modifier(FunFactFooter(topic: topic))
    }
}

private struct FunFactFooter: ViewModifier {
    let topic: FunFactTopic
    @AppStorage private var index: Int
    @Environment(\.surfaceTone) private var tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overscroll: CGFloat = 0
    @State private var revealed = false

    private static let threshold: CGFloat = 56

    init(topic: FunFactTopic) {
        self.topic = topic
        _index = AppStorage(wrappedValue: 0, "form.funFact.\(topic.rawValue)")
    }

    private var fact: String {
        let facts = topic.facts
        return facts[((index % facts.count) + facts.count) % facts.count]
    }

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                // How far the visible bottom is past the furthest resting position.
                let restingMax = max(geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height,
                                     -geo.contentInsets.top)
                // Clamped so ordinary scrolling does not call the action on every frame.
                return max(0, geo.contentOffset.y - restingMax)
            } action: { _, pulled in
                overscroll = pulled
                if pulled >= Self.threshold, !revealed {
                    revealed = true
                } else if pulled <= 1, revealed {
                    revealed = false
                    index += 1
                }
            }
            .overlay(alignment: .bottom) {
                let progress = min(overscroll / Self.threshold, 1)
                Text(fact)
                    .textStyle(.headline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, Space.xl)
                    .frame(maxWidth: 560)
                    .frame(height: overscroll)
                    .opacity(Double(progress))
                    .scaleEffect(reduceMotion ? 1 : 0.9 + 0.1 * progress)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("funfact.\(topic.rawValue)")
            }
            .sensoryFeedback(.impact(weight: .light), trigger: revealed) { _, isRevealed in isRevealed }
    }
}
