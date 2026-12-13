import SwiftUI

/// Angel Live 风格视觉主题与氛围组件
enum AngelTheme {
    /// 深邃柔和的 Apple TV 影院渐变背景
    static var ambientBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.07, blue: 0.12),
                    Color(red: 0.04, green: 0.05, blue: 0.08),
                    Color(red: 0.07, green: 0.06, blue: 0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Color(red: 0.28, green: 0.36, blue: 0.85).opacity(0.16),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 60,
                endRadius: 900
            )
            RadialGradient(
                colors: [
                    Color(red: 0.72, green: 0.25, blue: 0.58).opacity(0.10),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 40,
                endRadius: 760
            )
        }
        .ignoresSafeArea()
    }

    static func platformGradient(_ platform: LivePlatform) -> LinearGradient {
        switch platform {
        case .bilibili:
            return LinearGradient(
                colors: [Color(red: 0.98, green: 0.44, blue: 0.60), Color(red: 0.86, green: 0.28, blue: 0.48)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .huya:
            return LinearGradient(
                colors: [Color(red: 1.00, green: 0.68, blue: 0.14), Color(red: 0.93, green: 0.42, blue: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .douyu:
            return LinearGradient(
                colors: [Color(red: 1.00, green: 0.45, blue: 0.16), Color(red: 0.88, green: 0.22, blue: 0.10)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .douyin:
            return LinearGradient(
                colors: [Color(red: 0.12, green: 0.80, blue: 0.80), Color(red: 0.16, green: 0.26, blue: 0.48)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

/// 精致的呼吸态 LIVE 指示点
struct LiveStatusDot: View {
    let isLive: Bool

    var body: some View {
        Circle()
            .fill(isLive ? Color.green : Color.gray.opacity(0.65))
            .frame(width: 9, height: 9)
            .shadow(color: isLive ? .green.opacity(0.8) : .clear, radius: 4)
    }
}
