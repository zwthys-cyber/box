import SwiftUI

struct SplashView: View {
    let onDecision: (ContentView.Destination) -> Void

    @State private var isAnimating = false
    @State private var statusMessage: String?

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()

            VStack(spacing: 20) {
                GlowingLogo(size: 88)
                    .scaleEffect(isAnimating ? 1 : 0.6)
                    .opacity(isAnimating ? 1 : 0)

                Text("Orbix")
                    .font(.largeTitle.bold())
                    .opacity(isAnimating ? 1 : 0)
                    .offset(y: isAnimating ? 0 : 20)

                if let msg = statusMessage {
                    Text(msg)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                        .opacity(isAnimating ? 1 : 0)
                }

                ProgressView()
                    .padding(.top, 40)
                    .opacity(isAnimating ? 1 : 0)
            }
            .padding(.horizontal, 40)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.45)) {
                isAnimating = true
            }

            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                await decideDestination()
            }
        }
    }

    private func decideDestination() async {
        if !UserDefaults.standard.bool(forKey: "qbit_credentials_migrated") {
            let servers = await QBitApi.shared.loadServers()
            if servers.isEmpty, let old = CredentialsManager.shared.qBittorrent {
                let config = ServerConfig(name: old.name, host: old.host, port: old.port,
                                          username: old.username, password: old.password, https: old.https)
                await QBitApi.shared.upsertServer(config)
                await QBitApi.shared.setActiveServer(config)
            }
            CredentialsManager.shared.remove(.qBittorrent)
            UserDefaults.standard.set(true, forKey: "qbit_credentials_migrated")
        }

        // 2. qBittorrent configured → try connect
        let servers = await QBitApi.shared.loadServers()
        if !servers.isEmpty, let active = await QBitApi.shared.loadSavedConfig() {
            await QBitApi.shared.setActiveServer(active)
            let result = await QBitApi.shared.connect()
            if result.isSuccess {
                onDecision(.main)
                return
            }
            statusMessage = String(format: String(localized: "连接失败: %@\n请检查服务器配置", comment: "Connection failed, check server config"), result.message)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            onDecision(.serverSelection)
            return
        }

        onDecision(servers.isEmpty ? .welcome : .serverSelection)
    }
}

#if DEBUG
#Preview {
    SplashView(onDecision: { _ in })
}
#endif
