import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum RootRoute: Identifiable {
    case detail(VaultItem)
    case lan
    case player

    var id: String {
        switch self {
        case .detail(let item): return "detail-\(item.id.uuidString)"
        case .lan: return "lan"
        case .player: return "player"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: VaultStore
    @EnvironmentObject private var player: AudioEngine
    @EnvironmentObject private var lan: LANServer

    @State private var showImporter = false
    @State private var showSearch = false
    @State private var route: RootRoute?
    @State private var toast: String?

    var body: some View {
        ZStack(alignment: .top) {
            Palette.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if showSearch { searchField }
                chips
                content
                if player.current != nil { miniPlayer }
            }

            if let toast {
                ToastView(text: toast)
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: toast)
        .onChange(of: store.lastMessage) { _, newValue in
            guard let newValue else { return }
            flash(newValue)
            store.lastMessage = nil
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { store.importFiles(urls) }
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
            case .detail(let item):
                DetailView(item: item) { wantsPlay in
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
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("昏沉匣")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Palette.text)
                Text("\(store.items.count) 件 · \(store.totalSizeText)")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.sub)
            }
            Spacer()
            IconButton(symbol: showSearch ? "xmark" : "magnifyingglass",
                       tint: showSearch ? Palette.accent : Palette.sub) {
                showSearch.toggle()
                if !showSearch { store.query = "" }
            }
            IconButton(symbol: "wifi", tint: lan.running ? Palette.accent : Palette.sub) {
                route = .lan
            }
            IconButton(symbol: "plus", tint: Palette.accent) {
                showImporter = true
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
                .font(.system(size: 14))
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
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.stroke, lineWidth: 1))
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                VaultChip(text: "全部", selected: store.selectedKind == nil, count: store.items.count) {
                    store.selectedKind = nil
                }
                ForEach(VaultKind.allCases) { kind in
                    VaultChip(
                        text: kind.title,
                        selected: store.selectedKind == kind,
                        count: store.count(of: kind)
                    ) {
                        store.selectedKind = kind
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
                    columns: [GridItem(.adaptive(minimum: 104), spacing: 12)],
                    spacing: 16
                ) {
                    ForEach(store.filtered) { item in
                        VaultCell(item: item)
                            .onTapGesture { route = .detail(item) }
                            .contextMenu {
                                Button {
                                    route = .detail(item)
                                } label: { Label("详情", systemImage: "info.circle") }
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
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.sub)
            Text(store.query.isEmpty ? "右上角 + 导入，或者点 WiFi 用电脑传" : "换个词试试")
                .font(.system(size: 12))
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
                VaultCover(item: item, size: 38, corner: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.system(size: 11))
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
                Palette.bgLift
                    .overlay(alignment: .top) {
                        Rectangle().fill(Palette.stroke).frame(height: 0.5)
                    }
            )
            .contentShape(Rectangle())
            .onTapGesture { route = .player }
        }
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Palette.card))
            .overlay(Capsule().stroke(Palette.stroke, lineWidth: 1))
    }
}

struct VaultCover: View {
    let item: VaultItem
    var size: CGFloat
    var corner: CGFloat = 12

    var body: some View {
        ZStack {
            if item.kind == .wallpaper,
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
                    colors: [Palette.card, Palette.bgLift],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: item.kind.symbol)
                    .font(.system(size: size * 0.32, weight: .light))
                    .foregroundStyle(Palette.accent.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Palette.stroke, lineWidth: 1)
        )
    }
}