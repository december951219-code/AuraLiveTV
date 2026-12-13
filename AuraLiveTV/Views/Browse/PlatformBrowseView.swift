import SwiftUI

/// Angel Live 经典分区大厅：
/// 左侧毛玻璃边栏（平台切换 + 一级分区列表）+ 右侧二级子分区胶囊横滑 + 直播间大网格
struct PlatformBrowseView: View {
    @Binding var selectedPlatform: LivePlatform
    let onOpenRoom: (LiveRoom) -> Void

    @State private var parentCategories: [LiveCategory] = []
    @State private var selectedParent: LiveCategory?
    @State private var selectedSub: LiveCategory?

    @State private var rooms: [LiveRoom] = []
    @State private var currentPage = 1
    @State private var isLoadingCategories = false
    @State private var isLoadingRooms = false
    @State private var errorMessage: String?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 400, maximum: 420), spacing: 36)
    ]

    var body: some View {
        ZStack {
            AngelTheme.ambientBackground

            HStack(alignment: .top, spacing: 0) {
                // MARK: - 左侧 Angel Live 风格毛玻璃分区边栏
                VStack(alignment: .leading, spacing: 24) {
                    Text("平台与分区")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)

                    // 四个平台紧凑网格切换
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(LivePlatform.allCases) { platform in
                            let active = selectedPlatform == platform
                            Button {
                                guard selectedPlatform != platform else { return }
                                selectedPlatform = platform
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: platform.systemImage)
                                        .font(.caption.bold())
                                    Text(platform.shortName)
                                        .font(.caption.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(active ? platform.accentColor : Color.white.opacity(0.08))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 20)

                    Divider()
                        .background(Color.white.opacity(0.12))
                        .padding(.horizontal, 20)

                    // 一级分区列表
                    if isLoadingCategories {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.top, 40)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(parentCategories) { parent in
                                    let isSelected = selectedParent?.id == parent.id
                                    Button {
                                        selectedParent = parent
                                        selectedSub = parent.subCategories.first
                                        Task { await reloadRooms() }
                                    } label: {
                                        HStack {
                                            Text(parent.name)
                                                .font(.callout.weight(isSelected ? .bold : .medium))
                                                .lineLimit(1)
                                            Spacer()
                                            if isSelected {
                                                Image(systemName: "chevron.right")
                                                    .font(.caption.bold())
                                            }
                                        }
                                        .padding(.horizontal, 20)
                                        .padding(.vertical, 14)
                                        .background(
                                            isSelected
                                                ? selectedPlatform.accentColor.opacity(0.9)
                                                : Color.white.opacity(0.05)
                                        )
                                        .foregroundColor(.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .buttonStyle(.card)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 40)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(width: 340)
                .background(.ultraThinMaterial)
                .overlay(
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 1),
                    alignment: .trailing
                )

                // MARK: - 右侧主内容区：二级子分区胶囊 + 直播间卡片大网格
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selectedPlatform.displayName)
                                    .font(.title2.bold())
                                    .foregroundColor(.white)
                                if let subName = selectedSub?.name ?? selectedParent?.name {
                                    Text("当前分区：\(subName)")
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.6))
                                }
                            }
                            Spacer()
                            Button {
                                Task { await reloadRooms() }
                            } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                        }
                        .padding(.horizontal, 48)
                        .padding(.top, 24)

                        // 二级子分区横滑胶囊
                        if let subs = selectedParent?.subCategories, !subs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(subs) { sub in
                                        let isSelected = selectedSub?.id == sub.id
                                        Button {
                                            selectedSub = sub
                                            Task { await reloadRooms() }
                                        } label: {
                                            Text(sub.name)
                                                .font(.callout.weight(isSelected ? .bold : .regular))
                                                .padding(.horizontal, 20)
                                                .padding(.vertical, 9)
                                                .background(
                                                    isSelected
                                                        ? Color.white
                                                        : Color.white.opacity(0.10)
                                                )
                                                .foregroundColor(isSelected ? .black : .white)
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.card)
                                    }
                                }
                                .padding(.horizontal, 48)
                                .padding(.vertical, 6)
                            }
                        }

                        // 直播间卡片区
                        if isLoadingRooms && rooms.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView("正在加载直播间...")
                                    .padding(.vertical, 140)
                                Spacer()
                            }
                        } else if let error = errorMessage, rooms.isEmpty {
                            VStack(spacing: 18) {
                                Text(error).foregroundColor(.white.opacity(0.75))
                                Button("重试") {
                                    Task { await reloadRooms() }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 120)
                        } else if rooms.isEmpty {
                            Text("该分区暂时没有开播的直播间")
                                .foregroundColor(.white.opacity(0.6))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 120)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 44) {
                                ForEach(rooms) { room in
                                    LiveRoomCard(room: room) {
                                        onOpenRoom(room)
                                    }
                                }
                            }
                            .padding(.horizontal, 48)

                            HStack {
                                Spacer()
                                Button {
                                    Task { await loadNextPage() }
                                } label: {
                                    if isLoadingRooms {
                                        ProgressView()
                                    } else {
                                        Label("加载下一页", systemImage: "chevron.down.circle")
                                    }
                                }
                                .disabled(isLoadingRooms)
                                Spacer()
                            }
                            .padding(.vertical, 36)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            if parentCategories.isEmpty {
                await loadPlatformCategories()
            }
        }
        .onChange(of: selectedPlatform) { _ in
            Task { await loadPlatformCategories() }
        }
    }

    private func loadPlatformCategories() async {
        isLoadingCategories = true
        parentCategories = []
        selectedParent = nil
        selectedSub = nil
        rooms = []
        errorMessage = nil

        do {
            let fetched = try await LivePlatformManager.shared.fetchCategories(for: selectedPlatform)
            parentCategories = fetched
            selectedParent = fetched.first
            selectedSub = fetched.first?.subCategories.first
            isLoadingCategories = false
            await reloadRooms()
        } catch {
            isLoadingCategories = false
            errorMessage = error.localizedDescription
            await reloadRooms()
        }
    }

    private func reloadRooms() async {
        isLoadingRooms = true
        errorMessage = nil
        currentPage = 1
        do {
            if let targetCategory = selectedSub ?? selectedParent {
                rooms = try await LivePlatformManager.shared.fetchCategoryRooms(category: targetCategory, page: 1)
            } else {
                rooms = try await LivePlatformManager.shared.fetchRecommendedRooms(for: selectedPlatform, page: 1)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingRooms = false
    }

    private func loadNextPage() async {
        guard !isLoadingRooms else { return }
        isLoadingRooms = true
        let nextPage = currentPage + 1
        do {
            let more: [LiveRoom]
            if let targetCategory = selectedSub ?? selectedParent {
                more = try await LivePlatformManager.shared.fetchCategoryRooms(category: targetCategory, page: nextPage)
            } else {
                more = try await LivePlatformManager.shared.fetchRecommendedRooms(for: selectedPlatform, page: nextPage)
            }
            let existingIds = Set(rooms.map(\.id))
            let unique = more.filter { !existingIds.contains($0.id) }
            if !unique.isEmpty {
                rooms.append(contentsOf: unique)
                currentPage = nextPage
            }
        } catch {}
        isLoadingRooms = false
    }
}
