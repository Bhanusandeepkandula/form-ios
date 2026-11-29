import Foundation

/// Short research-backed reads on the Overview page. Every claim here is in the cited source;
/// sources were checked on 2026-11-29 (docs/revamp/OVERVIEW.md).
public struct OverviewTip: Sendable, Equatable, Identifiable {
    public struct Source: Sendable, Equatable, Identifiable {
        public var id: String { url }
        public var title: String
        public var publisher: String
        public var year: Int
        public var url: String
    }

    public var id: String
    public var title: String
    /// Asset name, `Articles/*`.
    public var image: String
    public var summary: String
    public var paragraphs: [String]
    public var sources: [Source]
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

    public static let all: [OverviewTip] = [
        OverviewTip(
            id: "steps", title: "How many steps are enough?", image: "Articles/how-many-steps",
            summary: "Fewer than 10,000 for most of the benefit.",
            paragraphs: [
                "A 2022 analysis of 15 studies followed about 47,000 adults who wore step counters. More daily steps went with a lower risk of dying early, up to a point.",
                "For adults under 60 the benefit levelled off at around 8,000 to 10,000 steps a day. For adults 60 and over it levelled off at around 6,000 to 8,000.",
                "So FORM never pushes you past that range. If you're already there, the plan holds steady instead of asking for more.",
            ],
            sources: [paluch]),
        OverviewTip(
            id: "build", title: "Build up slowly, on purpose", image: "Articles/small-habits",
            summary: "Small weekly steps beat a big jump.",
            paragraphs: [
                "WHO recommends adults get 150 to 300 minutes of moderate activity a week, plus muscle strengthening on 2 or more days. Some is better than none, and you can start small.",
                "FORM grows your targets by about 10% a week from your own recent average. It's a cautious, widely used rule of thumb rather than a proven law: a 2008 trial in new runners found a slower 10% plan didn't lower injuries compared with a standard plan.",
                "That's why the plan also keeps one easier day every week, and holds steady when you're busy.",
            ],
            sources: [who, buist]),
        OverviewTip(
            id: "sleep", title: "Why 7 hours is the floor", image: "Articles/sleep-consistency",
            summary: "Adults do best with 7 or more hours.",
            paragraphs: [
                "Sleep experts from the American Academy of Sleep Medicine and the Sleep Research Society agree that adults should sleep 7 hours or more a night, regularly.",
                "The National Sleep Foundation's panel recommends 7 to 9 hours for adults up to 64, and 7 to 8 hours from 65.",
                "A steady bedtime helps you get there. If you often feel unrested after enough sleep, that's worth raising with a clinician.",
            ],
            sources: [aasm, nsf]),
        OverviewTip(
            id: "water", title: "Do you really need 8 glasses?", image: "Articles/how-much-water",
            summary: "About 2 to 2.5 litres a day, food included.",
            paragraphs: [
                "The European Food Safety Authority set adequate water intakes of 2.0 litres a day for women and 2.5 litres for men, counting drinks and the water in food.",
                "Food usually covers around a fifth to a third of that, so drinks make up the rest. Hot weather, exercise, pregnancy and breastfeeding all raise the need.",
                "FORM's water goal starts from your body weight and never sits below the share that comes from drinks.",
            ],
            sources: [efsa]),
        OverviewTip(
            id: "protein", title: "Protein, strength and enough", image: "Articles/protein-basics",
            summary: "Strength work plus enough protein builds muscle.",
            paragraphs: [
                "A 2018 review of 49 trials found that extra protein helped people doing resistance training gain more strength and muscle.",
                "The gains in muscle levelled off at a total intake of about 1.6 g of protein per kg of body weight a day. More than that added little.",
                "FORM's protein range sits around that level, adjusted for your body. If you have kidney disease, your clinician sets it instead.",
            ],
            sources: [morton]),
    ]
}
