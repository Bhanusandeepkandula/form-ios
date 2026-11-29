import Foundation

/// Short research-backed reads on the Overview page. Every claim here is in the cited source;
/// the first seven sources were checked on 2026-11-29 (docs/revamp/OVERVIEW.md), the rest
/// (Reynolds, Buffey, Lally, Momma, ACSM, Pross, Windred, Drake, Chang) the same day against
/// their abstracts. Practical tips without a number are FORM's own advice, not research claims.
public struct OverviewTip: Sendable, Equatable, Identifiable {
    public struct Source: Sendable, Equatable, Identifiable {
        public var id: String { url }
        public var title: String
        public var publisher: String
        public var year: Int
        public var url: String
    }

    /// The small label over the article's art.
    public enum Category: String, Sendable {
        case walking, habits, strength, recovery, hydration, nutrition, sleep

        public var title: String { rawValue.capitalized }
    }

    /// One tip in the article: an SF Symbol, a short headline and a line or two of body.
    public struct Point: Sendable, Equatable, Identifiable {
        public var id: String { title }
        /// SF Symbol name.
        public var symbol: String
        public var title: String
        public var body: String
    }

    public var id: String
    public var title: String
    /// Asset name, `Articles/*`.
    public var image: String
    public var category: Category
    /// One line, for previews and VoiceOver hints.
    public var summary: String
    /// Short opening lines, one per paragraph.
    public var intro: [String]
    /// Three to six tips.
    public var points: [Point]
    public var sources: [Source]

    /// Every sentence in the article, for copy checks.
    public var allText: [String] {
        [title, summary] + intro + points.flatMap { [$0.title, $0.body] }
    }
}

public enum OverviewTips {
    public static let paluch = OverviewTip.Source(
        title: "Daily steps and all-cause mortality: a meta-analysis of 15 international cohorts",
        publisher: "Paluch et al., The Lancet Public Health", year: 2022,
        url: "https://pubmed.ncbi.nlm.nih.gov/35247352/")
    public static let who = OverviewTip.Source(
        title: "World Health Organization 2020 guidelines on physical activity and sedentary behaviour",
        publisher: "Bull et al., British Journal of Sports Medicine", year: 2020,
        url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7719906/")
    public static let buist = OverviewTip.Source(
        title: "No effect of a graded training program on the number of running-related injuries in novice runners",
        publisher: "Buist et al., American Journal of Sports Medicine", year: 2008,
        url: "https://research.rug.nl/en/publications/no-effect-of-a-graded-training-program-on-the-number-of-running-r/")
    public static let aasm = OverviewTip.Source(
        title: "Recommended amount of sleep for a healthy adult, a joint consensus statement",
        publisher: "Watson et al., AASM and Sleep Research Society, Sleep", year: 2015,
        url: "https://pubmed.ncbi.nlm.nih.gov/25979105/")
    public static let nsf = OverviewTip.Source(
        title: "National Sleep Foundation's sleep time duration recommendations",
        publisher: "Hirshkowitz et al., Sleep Health", year: 2015,
        url: "https://pubmed.ncbi.nlm.nih.gov/29073412/")
    public static let efsa = OverviewTip.Source(
        title: "Scientific opinion on dietary reference values for water",
        publisher: "EFSA Panel on Dietetic Products, Nutrition and Allergies, EFSA Journal", year: 2010,
        url: "https://www.efsa.europa.eu/en/press/news/nda100326")
    public static let morton = OverviewTip.Source(
        title: "A systematic review, meta-analysis and meta-regression of the effect of protein supplementation on resistance training-induced gains in muscle mass and strength",
        publisher: "Morton et al., British Journal of Sports Medicine", year: 2018,
        url: "https://pubmed.ncbi.nlm.nih.gov/28698222/")
    public static let reynolds = OverviewTip.Source(
        title: "Advice to walk after meals is more effective for lowering postprandial glycaemia in type 2 diabetes mellitus than advice that does not specify timing: a randomised crossover study",
        publisher: "Reynolds et al., Diabetologia", year: 2016,
        url: "https://pubmed.ncbi.nlm.nih.gov/27747394/")
    public static let buffey = OverviewTip.Source(
        title: "The acute effects of interrupting prolonged sitting time in adults with standing and light-intensity walking on biomarkers of cardiometabolic health: a systematic review and meta-analysis",
        publisher: "Buffey et al., Sports Medicine", year: 2022,
        url: "https://pubmed.ncbi.nlm.nih.gov/35147898/")
    public static let lally = OverviewTip.Source(
        title: "How are habits formed: modelling habit formation in the real world",
        publisher: "Lally et al., European Journal of Social Psychology", year: 2010,
        url: "https://doi.org/10.1002/ejsp.674")
    public static let momma = OverviewTip.Source(
        title: "Muscle-strengthening activities are associated with lower risk and mortality in major non-communicable diseases: a systematic review and meta-analysis of cohort studies",
        publisher: "Momma et al., British Journal of Sports Medicine", year: 2022,
        url: "https://pubmed.ncbi.nlm.nih.gov/35228201/")
    public static let acsm = OverviewTip.Source(
        title: "Progression models in resistance training for healthy adults",
        publisher: "American College of Sports Medicine position stand, Medicine and Science in Sports and Exercise", year: 2009,
        url: "https://pubmed.ncbi.nlm.nih.gov/19204579/")
    public static let pross = OverviewTip.Source(
        title: "Influence of progressive fluid restriction on mood and physiological markers of dehydration in women",
        publisher: "Pross et al., British Journal of Nutrition", year: 2013,
        url: "https://pubmed.ncbi.nlm.nih.gov/22716932/")
    public static let windred = OverviewTip.Source(
        title: "Sleep regularity is a stronger predictor of mortality risk than sleep duration: a prospective cohort study",
        publisher: "Windred et al., Sleep", year: 2024,
        url: "https://pubmed.ncbi.nlm.nih.gov/37738616/")
    public static let drake = OverviewTip.Source(
        title: "Caffeine effects on sleep taken 0, 3, or 6 hours before going to bed",
        publisher: "Drake et al., Journal of Clinical Sleep Medicine", year: 2013,
        url: "https://pubmed.ncbi.nlm.nih.gov/24235903/")
    public static let chang = OverviewTip.Source(
        title: "Evening use of light-emitting eReaders negatively affects sleep, circadian timing, and next-morning alertness",
        publisher: "Chang et al., PNAS", year: 2015,
        url: "https://pubmed.ncbi.nlm.nih.gov/25535358/")

    private typealias Point = OverviewTip.Point

    public static let all: [OverviewTip] = [
        OverviewTip(
            id: "steps", title: "How many steps are enough?", image: "Articles/how-many-steps", category: .walking,
            summary: "Fewer than 10,000 for most of the benefit.",
            intro: [
                "10,000 is a nice round number. It isn't a magic one.",
                "A 2022 analysis pooled 15 studies of about 47,000 adults who wore step counters. More daily steps went with a lower risk of dying early, up to a point.",
            ],
            points: [
                Point(symbol: "chart.line.flattrend.xyaxis", title: "Where it levels off",
                      body: "Under 60, the benefit levelled off at around 8,000 to 10,000 steps a day. At 60 and over, it levelled off at around 6,000 to 8,000."),
                Point(symbol: "arrow.up.right", title: "Every bit below that counts",
                      body: "Risk kept falling as steps went up, so moving from a quiet day to a moderate one is a real win."),
                Point(symbol: "bus.fill", title: "Walk the first and last stretch",
                      body: "Get off a stop early or park at the far end. It adds steps without adding a plan."),
                Point(symbol: "flag.fill", title: "FORM stops at enough",
                      body: "Your plan never pushes you past that range. If you're already there, it holds steady instead of asking for more."),
            ],
            sources: [paluch]),
        OverviewTip(
            id: "meals", title: "A short walk after meals", image: "Articles/walk-after-meals", category: .walking,
            summary: "A few easy minutes after eating helps with blood sugar.",
            intro: [
                "You don't need a long walk to help your body handle a meal.",
                "A few easy minutes on your feet after eating can soften the rise in blood sugar that follows.",
            ],
            points: [
                Point(symbol: "fork.knife", title: "Ten minutes after main meals",
                      body: "In a 2016 trial of 41 adults with type 2 diabetes, a 10 minute walk after each main meal lowered blood sugar after eating by about 12%, compared with one 30 minute walk at any time."),
                Point(symbol: "moon.fill", title: "Dinner is a good place to start",
                      body: "In that trial, the biggest difference came after the evening meal."),
                Point(symbol: "figure.walk", title: "An easy pace is enough",
                      body: "A 2022 review of lab studies found that breaking up sitting with light walking lowered blood sugar and insulin after meals. Walking did more than standing."),
                Point(symbol: "stethoscope", title: "Check what fits your care",
                      body: "If you live with diabetes or a heart condition, ask your clinician how walking after meals fits your plan."),
            ],
            sources: [reynolds, buffey]),
        OverviewTip(
            id: "build", title: "Build up slowly, on purpose", image: "Articles/small-habits", category: .habits,
            summary: "Small weekly steps beat a big jump.",
            intro: [
                "Big jumps feel great for a week. Small steps tend to stick.",
                "WHO recommends adults get 150 to 300 minutes of moderate activity a week, plus muscle strengthening on 2 or more days. Some is better than none, and you can start small.",
            ],
            points: [
                Point(symbol: "chart.line.uptrend.xyaxis", title: "About 10% a week",
                      body: "FORM grows your targets by about 10% a week from your own recent average. It's a cautious rule of thumb, not a proven law: a 2008 trial in new runners found a 10% plan didn't lower injuries compared with a standard plan."),
                Point(symbol: "link", title: "Tie it to something you already do",
                      body: "In a 2010 study of people building a new daily habit, each one was tied to a daily cue, like after breakfast. Pick a moment you already have."),
                Point(symbol: "calendar", title: "Give it a couple of months",
                      body: "In that study, a new habit took around 66 days to feel automatic, and anywhere from 18 to an estimated 254 days."),
                Point(symbol: "arrow.uturn.forward", title: "Missing a day is fine",
                      body: "Skipping a single day didn't knock people off track. Being very on and off did."),
                Point(symbol: "leaf.fill", title: "One easier day a week",
                      body: "Your plan keeps one lighter day every week, and holds steady when life gets busy."),
            ],
            sources: [who, buist, lally]),
        OverviewTip(
            id: "strength", title: "Strength, twice a week", image: "Articles/strength-twice-a-week", category: .strength,
            summary: "Two short sessions cover most of the benefit.",
            intro: [
                "Walking is great for your heart. Your muscles want a bit of load too.",
                "WHO recommends muscle strengthening that works all the major muscle groups on 2 or more days a week.",
            ],
            points: [
                Point(symbol: "timer", title: "30 to 60 minutes a week",
                      body: "A 2022 review of long-term studies linked about 30 to 60 minutes of strength work a week with a 10 to 20% lower risk of dying early, and of heart disease and cancer."),
                Point(symbol: "plus.forwardslash.minus", title: "More isn't clearly better",
                      body: "Beyond that amount, the same review couldn't say whether extra strength work added more."),
                Point(symbol: "figure.walk", title: "Pair it with walking",
                      body: "People who did both strength and aerobic activity had an even lower risk than those who did neither."),
                Point(symbol: "calendar", title: "Two or three days to start",
                      body: "For beginners, the American College of Sports Medicine suggests 2 to 3 strength sessions a week."),
                Point(symbol: "house.fill", title: "No gym needed",
                      body: "Body weight moves like squats and wall push-ups are an easy place to begin."),
            ],
            sources: [who, momma, acsm]),
        OverviewTip(
            id: "recovery", title: "Rest days are part of the plan", image: "Articles/recovery-days", category: .recovery,
            summary: "Easier days keep you coming back.",
            intro: [
                "Rest days aren't a break from the plan. They're in it.",
                "Your FORM plan keeps one easier day every week, and a lighter day is never something to make up for.",
            ],
            points: [
                Point(symbol: "calendar", title: "Space out strength days",
                      body: "The American College of Sports Medicine suggests 2 to 3 strength sessions a week for beginners, which leaves days in between."),
                Point(symbol: "figure.walk", title: "Easy movement still counts",
                      body: "WHO's guidelines say some activity is better than none, light activity included. A gentle walk on a rest day is a fine choice."),
                Point(symbol: "moon.zzz.fill", title: "Protect your sleep",
                      body: "Sleep experts agree adults should get 7 hours or more a night, regularly."),
                Point(symbol: "arrow.forward", title: "No catching up",
                      body: "FORM never adds extra work after a lighter day. The plan simply carries on."),
                Point(symbol: "hand.raised.fill", title: "Pain is a stop sign",
                      body: "Sharp or lasting pain is a reason to rest and check with a clinician, not to push through."),
            ],
            sources: [acsm, who, aasm]),
        OverviewTip(
            id: "water", title: "Do you really need 8 glasses?", image: "Articles/how-much-water", category: .hydration,
            summary: "About 2 to 2.5 litres a day, food included.",
            intro: [
                "Eight glasses is a handy reminder, not a rule.",
                "The European Food Safety Authority set adequate water intakes of 2.0 litres a day for women and 2.5 litres for men, counting drinks and the water in food.",
            ],
            points: [
                Point(symbol: "fork.knife", title: "Food does some of the work",
                      body: "Food usually covers about 20 to 30% of that, so drinks make up the rest."),
                Point(symbol: "cup.and.saucer.fill", title: "Most drinks count",
                      body: "Those targets include water from all kinds of drinks, not only plain water."),
                Point(symbol: "thermometer.sun.fill", title: "Some days need more",
                      body: "Hot weather, exercise, pregnancy and breastfeeding all raise the need. EFSA adds about 300 ml a day in pregnancy and 700 ml while breastfeeding."),
                Point(symbol: "drop.fill", title: "Your goal starts from you",
                      body: "FORM's water goal starts from your body weight and never sits below the share that comes from drinks."),
            ],
            sources: [efsa]),
        OverviewTip(
            id: "hydration", title: "Why staying topped up helps", image: "Articles/why-hydration", category: .hydration,
            summary: "Running low can leave you tired and foggy.",
            intro: [
                "Running low on water doesn't only make you thirsty.",
                "In a 2013 study, 20 healthy women went about a day without drinking. They felt less alert, more tired and more muddled than on a normal day.",
                "It was a small study, run with a drinks company's research team, so take it as a nudge.",
            ],
            points: [
                Point(symbol: "eye.fill", title: "Watch the early signs",
                      body: "In that study, thirst and darker urine were among the earliest signs."),
                Point(symbol: "sunrise.fill", title: "Start the day with a glass",
                      body: "A drink soon after waking gets you going before the day gets busy."),
                Point(symbol: "waterbottle.fill", title: "Keep a bottle in sight",
                      body: "On your desk or in your bag, it makes sipping the easy choice."),
                Point(symbol: "carrot.fill", title: "Food helps too",
                      body: "Fruit, vegetables and soup all add water. EFSA's targets count food as well as drinks."),
            ],
            sources: [pross, efsa]),
        OverviewTip(
            id: "protein", title: "Protein, strength and enough", image: "Articles/protein-basics", category: .nutrition,
            summary: "Strength work plus enough protein builds muscle.",
            intro: [
                "Protein gets a lot of hype. The useful part is simple.",
                "A 2018 review of 49 trials found that extra protein helped people doing resistance training gain more strength and muscle.",
            ],
            points: [
                Point(symbol: "scalemass.fill", title: "About 1.6 g per kg is plenty",
                      body: "Gains in muscle levelled off at a total intake of about 1.6 g of protein per kg of body weight a day. More than that added little."),
                Point(symbol: "dumbbell.fill", title: "It works with training",
                      body: "Every trial in that review paired protein with resistance training, so the two go together."),
                Point(symbol: "fork.knife", title: "The day's total is what counts",
                      body: "That 1.6 g figure is your total for the day, from meals and any shakes combined."),
                Point(symbol: "target", title: "Your range",
                      body: "FORM's protein range sits around that level, adjusted for your body."),
                Point(symbol: "cross.case.fill", title: "Kidney disease changes things",
                      body: "If you have kidney disease, your clinician sets your protein instead, and FORM shows no target."),
            ],
            sources: [morton]),
        OverviewTip(
            id: "sleep", title: "Why 7 hours is the floor", image: "Articles/sleep-consistency", category: .sleep,
            summary: "Adults do best with 7 or more hours.",
            intro: [
                "How long you sleep matters. So does when.",
                "Sleep experts from the American Academy of Sleep Medicine and the Sleep Research Society agree that adults should sleep 7 hours or more a night, regularly.",
            ],
            points: [
                Point(symbol: "clock.fill", title: "7 to 9 hours for most adults",
                      body: "The National Sleep Foundation's panel recommends 7 to 9 hours for adults up to 64, and 7 to 8 hours from 65."),
                Point(symbol: "calendar", title: "Keep a steady rhythm",
                      body: "In a 2024 study of about 61,000 UK adults wearing activity trackers, regular sleep timing predicted the risk of dying early better than sleep length did."),
                Point(symbol: "alarm.fill", title: "Pick a wake up time you can keep",
                      body: "Most days, weekends included. It's the simplest anchor for a steady week."),
                Point(symbol: "stethoscope", title: "Still tired? Ask",
                      body: "If you often feel unrested after enough sleep, that's worth raising with a clinician."),
            ],
            sources: [aasm, nsf, windred]),
        OverviewTip(
            id: "winddown", title: "Wind down for better sleep", image: "Articles/wind-down", category: .sleep,
            summary: "Your evening shapes your night.",
            intro: [
                "Good sleep starts a few hours before bed.",
                "What you drink and what you look at in the evening can push sleep later. Both studies below were small, so treat these as habits worth trying.",
            ],
            points: [
                Point(symbol: "cup.and.saucer.fill", title: "Last coffee, six hours out",
                      body: "In a 2013 study, a strong dose of caffeine 6 hours before bed still cut sleep by more than an hour, and people didn't notice."),
                Point(symbol: "book.fill", title: "Swap the screen for paper",
                      body: "In a 2015 lab study, reading on a light-emitting tablet before bed meant less melatonin, a later body clock, longer to fall asleep and a groggier morning than reading a printed book."),
                Point(symbol: "lamp.table.fill", title: "Dim things down",
                      body: "Light in the evening was enough to shift the body clock in that study, so softer lights in the last hour are worth a try."),
                Point(symbol: "moon.zzz.fill", title: "Keep a little routine",
                      body: "The same few steps each night, like a shower, a few pages and lights out, give your evening a clear end."),
            ],
            sources: [drake, chang]),
    ]
}
