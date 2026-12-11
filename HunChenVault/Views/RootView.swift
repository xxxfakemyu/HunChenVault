import SwiftUI
import UIKit

enum RootRoute: Identifiable {
    case detail(VaultItem)
    case lan
    case player
    case picker
    case settings
    case download
    case editor(VaultItem)

    var id: String {
        switch self {
        case .detail(let item): return "detail-\(item.id.uuidString)"
        case .lan: return "lan"
        case .player: return "player"
        case .picker: return "picker"
        case .settings: return "settings"
        case .download: return "download"
        case .editor(let item): return "editor-\(item.id.uuidString)"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: VaultStore
    @EnvironmentObject private var player: AudioEngine
    @EnvironmentObject private var lan: LANServer
    @EnvironmentObject private var settings: UISettings
    @EnvironmentObject private var downloads: DownloadCenter
    @Environment(\.scenePhase) private var phase

    @State private var showSearch = false
    @State private var route: RootRoute?
    @State private var toast: String?
    @State private var pendingCategory: String?

    var body: some View {
        ZStack(alignment: .top) {
            BackgroundLayer()

            VStack(spacing: 0) {
                header
                if showSearch { searchField }
                chips
                content
                if player.current != nil { miniPlayer }
            }
            .id((settings.fontPostScript ?? "system") + settings.theme.key)

            if let toast {
                ToastView(text: toast)
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: toast)
        .onAppear {
            downloads.onFileReady = { url in
                store.importFiles([url])
            }
            store.drainInbox()
            store.scanMissingIcons()
        }
        .onChange(of: phase) { _, newPhase in
            // 后台下载下完可能是在 App 不在前台的时候，回到前台统一扫一遍收件箱
            if newPhase == .active { store.drainInbox() }
        }
        .onChange(of: store.lastMessage) { _, newValue in
            guard let newValue else { return }
            flash(newValue)
            store.lastMessage = nil
        }
        .sheet(item: $route) { target in
            switch target {
            case .lan:
                LANView()
                    .environmentObject(lan)
                    .environmentObject(store)
            case .player:
                PlayerView()
                    .environmentObject(player)
                    .environmentObject(store)
            case .settings:
                SettingsView()
                    .environmentObject(settings)
                    .environmentObject(store)
            case .download:
                DownloadView()
                    .environmentObject(downloads)
                    .environmentObject(store)
            case .editor(let item):
                IPAEditorView(item: item) {
                    route = nil
                }
                .environmentObject(store)
            case .picker:
                DocumentPicker { urls in
                    route = nil
                    let target = pendingCategory
                    pendingCategory = nil
                    store.importFiles(urls, into: target)
                }
                .ignoresSafeArea()
            case .detail(let item):
                DetailView(item: item, onEditArchive: {
                    route = .editor(item)
                }) { wantsPlay in
                    route = nil
                    if wantsPlay {
                        player.play(item)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            route = .player
                        }
                    }
                } onDelete: {
                    route = nil
                    store.delete(item)
                }
                .environmentObject(store)
                .environmentObject(player)
            }
        }
    }

    private func flash(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == text { toast = nil }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .center, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text("昏沉匣")
                    .font(vFont(26, .bold))
                    .foregroundStyle(Palette.text)
                Text("\(store.items.count) 件 · \(store.totalSizeText)")
                    .font(vFont(12))
                    .foregroundStyle(Palette.sub)
            }
            Spacer(minLength: 4)
            IconButton(symbol: showSearch ? "xmark" : "magnifyingglass",
                       tint: showSearch ? Palette.accent : Palette.sub) {
                showSearch.toggle()
                if !showSearch { store.query = "" }
            }
            IconButton(symbol: downloads.hasActive ? "arrow.down.circle.fill" : "arrow.down.to.line",
                       tint: downloads.hasActive ? Palette.accent : Palette.sub) {
                route = .download
            }
            IconButton(symbol: "wifi", tint: lan.running ? Palette.accent : Palette.sub) {
                route = .lan
            }
            IconButton(symbol: "gearshape", tint: Palette.sub) {
                route = .settings
            }
            IconButton(symbol: "plus", tint: Palette.accent) {
                pendingCategory = store.selectedCategory
                route = .picker
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Palette.sub)
            TextField("搜标题、标签、备注", text: $store.query)
                .textFieldStyle(.plain)
                .font(vFont(14))
                .foregroundStyle(Palette.text)
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.sub)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                VaultChip(text: "全部", selected: store.selectedCategory == nil, count: store.items.count) {
                    store.selectedCategory = nil
                }
                ForEach(store.categories) { cat in
                    VaultChip(
                        text: cat.name,
                        selected: store.selectedCategory == cat.id,
                        count: store.count(of: cat.id)
                    ) {
                        store.selectedCategory = cat.id
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        if store.filtered.isEmpty {
            emptyView
        } else {
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                    spacing: 14
                ) {
                    ForEach(store.filtered) { item in
                        VaultCell(item: item, symbol: store.symbol(of: item.category))
                            .contentShape(Rectangle())
                            .onTapGesture { route = .detail(item) }
                            .contextMenu {
                                Button {
                                    route = .detail(item)
                                } label: { Label("详情", systemImage: "info.circle") }

                                Menu {
                                    ForEach(store.categories) { cat in
                                        Button {
                                            store.move(item, to: cat.id)
                                        } label: {
                                            if cat.id == item.category {
                                                Label("\(cat.name)（当前）", systemImage: "checkmark")
                                            } else {
                                                Label(cat.name, systemImage: cat.symbol)
                                            }
                                        }
                                    }
                                } label: {
                                    Label("移到分类", systemImage: "folder")
                                }

                                Button(role: .destructive) {
                                    store.delete(item)
                                } label: { Label("删除", systemImage: "trash") }
                            }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 40, weight: .thin))
                .foregroundStyle(Palette.sub.opacity(0.6))
            Text(store.query.isEmpty ? "匣子是空的" : "没找到")
                .font(vFont(15, .medium))
                .foregroundStyle(Palette.sub)
            Text(store.query.isEmpty ? "右上角 + 导入，或者点 WiFi 用电脑传" : "换个词试试")
                .font(vFont(12))
                .foregroundStyle(Palette.sub.opacity(0.7))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 迷你播放条

    @ViewBuilder
    private var miniPlayer: some View {
        if let item = player.current {
            HStack(spacing: 12) {
                VaultCover(item: item, size: 38, corner: 8, symbol: store.symbol(of: item.category))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(vFont(13, .medium))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(vFont(11))
                        .foregroundStyle(Palette.sub)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.text)
                }
                Button {
                    route = .player
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.sub)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Palette.card.opacity(0.92)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 0.5)
                    }
            )
            .contentShape(Rectangle())
            .onTapGesture { route = .player }
        }
    }
}

struct BackgroundLayer: View {
    @EnvironmentObject private var settings: UISettings
    @EnvironmentObject private var downloads: DownloadCenter
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.bg
                if let image = settings.background {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: settings.blur)
                    Color.black.opacity(settings.dim)
                    LinearGradient(
                        colors: [Color.black.opacity(0.35), Color.clear, Color.black.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    LinearGradient(
                        colors: [Palette.bg, Palette.bgLift],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(vFont(12, .medium))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Palette.cardLift))
    }
}

struct VaultCover: View {
    let item: VaultItem
    var size: CGFloat
    var corner: CGFloat = 12
    var symbol: String = "doc"

    var body: some View {
        ZStack {
            if item.isImage,
               let img = UIImage(contentsOfFile: item.fileURL.path) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else if let cover = VaultImporter.coverImage(named: item.cover) {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Palette.cardLift, Palette.card],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: symbol)
                    .font(.system(size: size * 0.32, weight: .light))
                    .foregroundStyle(Palette.accent.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}