import SwiftUI

/// Compatibility wrapper while callers move to pushing `AccountView`: the account page in its
/// own NavigationStack with a Done button, for presenting as a sheet.
struct ProfileSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AccountView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}
