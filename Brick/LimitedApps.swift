import SwiftUI
import FamilyControls

struct LimitedApps: View {
    let title: String
    @Binding var selection: FamilyActivitySelection
    var catalog: Binding<FamilyActivitySelection>? = nil
    @State private var warning: String?

    var body: some View {
        VStack(alignment: .leading) {
            Text("Choose up to two individual apps · \(selection.applicationTokens.count) of 2")
                .font(.subheadline).padding(.horizontal)
            if let warning { Text(warning).foregroundStyle(.red).padding(.horizontal) }
            if let catalog, !selection.applicationTokens.isEmpty {
                NavigationLink {
                    VStack {
                        Text("Select all app categories so THIP can subtract your exceptions. Repeat this setup if you install more apps.").padding()
                        FamilyActivityPicker(selection: catalog)
                    }.navigationTitle("Screen Time setup")
                } label: {
                    Label(catalog.wrappedValue.applicationTokens.isEmpty ? "Set up Screen Time exclusions" : "Refresh Screen Time app list", systemImage: "apps.iphone")
                }.padding(.horizontal)
            }
            FamilyActivityPicker(selection: Binding(
                get: { selection },
                set: { next in
                    guard next.categoryTokens.isEmpty, next.webDomainTokens.isEmpty,
                          next.applicationTokens.count <= Habit.appExceptionLimit else {
                        warning = "Select up to two apps individually. Expand a category to choose an app."
                        return
                    }
                    warning = nil
                    selection = next
                }
            ))
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
