import SwiftUI

struct ContentView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            Divider().overlay(Theme.stroke)
            HStack(spacing: 0) {
                PadSurfaceView()
                    .padding(Space.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider().overlay(Theme.stroke)
                InspectorView()
                    .frame(width: 300)
            }
            Divider().overlay(Theme.stroke)
            CaptureBar()
        }
        .background(Theme.background)
        .frame(minWidth: 1040, minHeight: 700)
    }
}
