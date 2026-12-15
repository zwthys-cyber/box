import SwiftUI

struct ContentView: View {
    @State private var destination: Destination = .splash
    @State private var showLoginFromWelcome = false
    @State private var deepLinkTab: Int?

    enum Destination {
        case splash
        case welcome
        case serverSelection
        case main
    }

    var body: some View {
        VStack(spacing: 0) {
            switch destination {
            case .splash:
                SplashView(onDecision: { decision in
                    withAnimation(.easeInOut(duration: 0.3)) {
                        destination = decision
                    }
                })
            case .welcome:
                WelcomeView(onAddServer: {
                    showLoginFromWelcome = true
                })
                .sheet(isPresented: $showLoginFromWelcome) {
                    LoginView { config in
                        showLoginFromWelcome = false
                        Task {
                            await QBitApi.shared.setActiveServer(config)
                            let result = await QBitApi.shared.connect()
                            await MainActor.run {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    destination = result.isSuccess ? .main : .serverSelection
                                }
                            }
                        }
                    }
                }
            case .serverSelection:
                ServerSelectionView(onConnected: {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        destination = .main
                    }
                })
            case .main:
                MainTabView(initialTab: deepLinkTab, onLogout: {
                    deepLinkTab = nil
                    withAnimation(.easeInOut(duration: 0.3)) {
                        destination = .serverSelection
                    }
                })
            }
        }
        .animation(.easeInOut(duration: 0.3), value: destination)
        .onOpenURL { _ in navigateToSearch() }
        .onReceive(NotificationCenter.default.publisher(for: .openSearch)) { _ in navigateToSearch() }
        .onAppear {
            if AppDelegate.pendingShortcut == "search" {
                AppDelegate.pendingShortcut = nil
                navigateToSearch()
            }
        }
    }

    private func navigateToSearch() {
        deepLinkTab = 2
    }
}
