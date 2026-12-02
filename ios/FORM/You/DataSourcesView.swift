import SwiftUI

/// You > Data sources: where FORM's food numbers come from, with the credit lines each licence
/// asks for (USDA FoodData Central, Open Food Facts under the ODbL).
struct DataSourcesView: View {
    private var sources: [FoodDatabase.Source] { FoodDatabase.shared?.sources ?? [] }

    var body: some View {
        Form {
            Section {
                Text("Food values come from public food databases stored on this iPhone. Searching, scanning a barcode and matching what you describe all happen here, nothing is sent anywhere.")
                    .textStyle(.subheadline)
            }
            if sources.isEmpty {
                Section { Text("The food database isn't installed in this build.").textStyle(.body) }
            }
            ForEach(sources, id: \.self) { source in
                Section(source.name) {
                    if let version = source.version { row("Version", version) }
                    if let licence = source.licence { row("Licence", licence) }
                    if let attribution = source.attribution {
                        Text(attribution).textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                    if let link = source.url.flatMap(URL.init(string:)) {
                        Link("Open the source", destination: link).textStyle(.body)
                    }
                }
            }
            Section {
                Text("Packaged foods come from Open Food Facts, a crowd-made database. Its values can contain mistakes, so check the pack. FORM's subset of it stays under the Open Database License.")
                    .textStyle(.footnote).foregroundStyle(Palette.inkSecondary)
            }
        }
        .navigationTitle("Data sources")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("dataSources")
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) { Text(value).textStyle(.body) }
    }
}
