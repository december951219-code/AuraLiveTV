import SwiftUI

/// Angel Live 风格毛玻璃平台徽章
struct PlatformBadge: View {
    let platform: LivePlatform

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: platform.systemImage)
                .font(.caption2.bold())
            Text(platform.shortName)
                .font(.caption2.bold())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(platform.accentColor.opacity(0.88), in: Capsule())
        .foregroundColor(.white)
    }
}

/// Angel Live 标志性直播间卡片：
/// 上半部分为独立视差浮起的 16:9 高清封面（内置毛玻璃角标），下半部分为清爽的圆形主播头像 + 标题 + 主播名
struct LiveRoomCard: View {
    let room: LiveRoom
    var subtitleOverride: String? = nil
    let onSelect: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 独立浮起的 16:9 封面按钮（使用 tvOS 原生 .card 获得影院级视差高光与缩放）
            Button(action: onSelect) {
                ZStack {
                    coverImage
                        .frame(width: 400, height: 225)
                        .clipped()

                    // 底部轻度暗角，确保左下/右下角标清晰可读
                    LinearGradient(
                        colors: [.clear, .clear, .black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack {
                        // 顶部左右角标
                        HStack {
                            PlatformBadge(platform: room.platform)
                            Spacer()
                            HStack(spacing: 6) {
                                LiveStatusDot(isLive: room.isLive)
                                Text(room.isLive ? room.formattedViewerCount : "未开播")
                                    .font(.caption2.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .foregroundColor(.white)
                        }
                        Spacer()
                        // 右下角分区标签
                        if !room.areaName.isEmpty || subtitleOverride != nil {
                            HStack {
                                Spacer()
                                Text(subtitleOverride ?? room.areaName)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(.white.opacity(0.92))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.52), in: Capsule())
                            }
                        }
                    }
                    .padding(14)
                }
                .frame(width: 400, height: 225)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.card)
            .focused($isFocused)

            // 封面下方：Angel Live 标志性的圆形头像 + 两行通透文字排版
            HStack(alignment: .center, spacing: 14) {
                avatarView
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(
                                isFocused ? room.platform.accentColor : Color.white.opacity(0.18),
                                lineWidth: isFocused ? 2.5 : 1
                            )
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(room.title.isEmpty ? "\(room.streamerName)的直播间" : room.title)
                        .font(.callout.weight(isFocused ? .bold : .semibold))
                        .foregroundColor(isFocused ? .white : .white.opacity(0.92))
                        .lineLimit(1)

                    Text(room.streamerName)
                        .font(.caption)
                        .foregroundColor(isFocused ? .white.opacity(0.85) : .white.opacity(0.58))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(width: 400, alignment: .leading)
            .animation(.easeOut(duration: 0.18), value: isFocused)
        }
    }

    @ViewBuilder
    private var coverImage: some View {
        if let url = URL(string: room.coverURL), !room.coverURL.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                case .failure:
                    placeholderCover
                case .empty:
                    placeholderCover
                        .overlay(ProgressView().scaleEffect(0.9))
                @unknown default:
                    placeholderCover
                }
            }
        } else {
            placeholderCover
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        if let url = URL(string: room.avatarURL), !room.avatarURL.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                default:
                    placeholderAvatar
                }
            }
        } else {
            placeholderAvatar
        }
    }

    private var placeholderAvatar: some View {
        ZStack {
            AngelTheme.platformGradient(room.platform)
            Image(systemName: "person.fill")
                .font(.caption.bold())
                .foregroundColor(.white.opacity(0.85))
        }
    }

    private var placeholderCover: some View {
        ZStack {
            LinearGradient(
                colors: [room.platform.accentColor.opacity(0.35), Color(white: 0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: room.platform.systemImage)
                .font(.system(size: 46))
                .foregroundColor(.white.opacity(0.35))
        }
    }
}
