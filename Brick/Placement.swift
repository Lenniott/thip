import SwiftUI

struct Placement: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Test before you stick", systemImage: "wave.3.right")
                .font(.headline)
            Text("Leave the backing on for testing. Avoid metal.")
            Text("Pick a protected spot a short walk away.")
        }
        .font(.subheadline)
        .padding(.vertical, 4)
    }
}
