import SwiftUI

/// Shown while no server is saved: a centred symbol, title and one sentence, and one button,
/// Get Started. The button opens the steps (``FirstRunSteps``) in a sheet; the step chosen
/// there runs once the sheet has gone, so the next sheet can open.
struct FirstRunView: View {
    let scan: () -> Void
    let signIn: () -> Void
    let enterAddress: () -> Void
    @State private var isShowingSteps = false
    @State private var chosen: Step?
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 72

    private enum Step {
        case scan, signIn, enterAddress
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "terminal")
                    .font(.system(size: symbolSize, weight: .light))
                    .foregroundStyle(.tint)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                Text("Connect to a wex-server")
                    .font(.title.bold())
                Text("Terminals run on the computer and keep running when this device sleeps or disconnects.")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 40)
                Button("Get Started") { isShowingSteps = true }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
        .sheet(isPresented: $isShowingSteps, onDismiss: runChosen) {
            NavigationStack {
                FirstRunSteps(
                    scan: { choose(.scan) }, signIn: { choose(.signIn) }, enterAddress: { choose(.enterAddress) }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { isShowingSteps = false }
                    }
                }
            }
        }
    }

    private func choose(_ step: Step) {
        chosen = step
        isShowingSteps = false
    }

    private func runChosen() {
        guard let step = chosen else { return }
        chosen = nil
        switch step {
        case .scan: scan()
        case .signIn: signIn()
        case .enterAddress: enterAddress()
        }
    }
}
