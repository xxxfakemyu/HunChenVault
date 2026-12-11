import SwiftUI
import UIKit

struct DownloadView: View {
    @EnvironmentObject private var downloads: DownloadCenter
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var link = ""
    @State private var probe: DownloadCenter.Probe?
    @State private var checking = false

    var body: some View {
        ZStack(alignment: .top) {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    linkCard
                    if !downloads.jobs.isEmpty { jobsCard }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
        .task(id: link) {
            probe = nil
            let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 8 else { return }
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            checking = true
            let found = await downloads.inspect(text)
            checking = false
            guard !Task.isCancelled else { return }
            probe = found
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("链接下载")
                    .font(vFont(22, .bold))
                    .foregroundStyle(Palette.text)
                Text("下完自动认类型，放进对应的分类")
                    .font(vFont(12))
                    .foregroundStyle(Palette.sub)
            }
            Spacer()
            IconButton(symbol: "xmark") { dismiss() }
        }
    }

    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.sub)
                TextField("粘贴直链，https://…", text: $link)
                    .textFieldStyle(.plain)
                    .font(vFont(13))
                    .foregroundStyle(Palette.text)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { link = UIPasteboard.general.string ?? link }
                if !link.isEmpty {
                    Button {
                        link = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.sub)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.bgLift))

            Button {
                if let text = UIPasteboard.general.string {
                    link = text
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard")
                    Text("从剪贴板填入")
                }
                .font(vFont(12, .medium))
                .foregroundStyle(Palette.accent)
            }
            .buttonStyle(.plain)

            if checking {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    Text("正在看这个链接…")
                        .font(vFont(12))
                        .foregroundStyle(Palette.sub)
                }
            } else if let probe {
                VStack(alignment: .leading, spacing: 5) {
                    Text(probe.name)
                        .font(vFont(13, .medium))
                        .foregroundStyle(Palette.text)
                        .lineLimit(2)
                    Text("\(probe.size > 0 ? ByteCountFormatter.string(fromByteCount: probe.size, countStyle: .file) : "大小未知") · 存入「\(probe.categoryName)」")
                        .font(vFont(11))
                        .foregroundStyle(Palette.sub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.bgLift))

                Button {
                    downloads.start(probe)
                    link = ""
                    self.probe = nil
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.to.line")
                        Text("收下")
                    }
                    .font(vFont(14, .semibold))
                    .foregroundStyle(Palette.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accent))
                }
                .buttonStyle(.plain)
            } else if link.trimmingCharacters(in: .whitespacesAndNewlines).count >= 8 {
                Text("这个链接读不出来，检查一下是不是完整的直链")
                    .font(vFont(11))
                    .foregroundStyle(Palette.danger.opacity(0.9))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private var jobsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("下载")
                    .font(vFont(12, .semibold))
                    .foregroundStyle(Palette.sub)
                Spacer()
                Button {
                    downloads.clearFinished()
                } label: {
                    Text("清掉已结束")
                        .font(vFont(11))
                        .foregroundStyle(Palette.sub)
                }
                .buttonStyle(.plain)
            }

            ForEach(downloads.jobs) { job in
                jobRow(job)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
    }

    private func jobRow(_ job: DownloadCenter.Job) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: job.state == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(job.state == .done ? Palette.ok : Palette.accent)
                Text(job.fileName)
                    .font(vFont(12.5, .medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    downloads.cancel(job.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.sub)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Palette.cardLift))
                }
                .buttonStyle(.plain)
            }

            switch job.state {
            case .running:
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.cardLift)
                        Capsule()
                            .fill(Palette.accent)
                            .frame(width: max(4, geo.size.width * job.progress))
                    }
                }
                .frame(height: 5)

                HStack {
                    Text(job.expected > 0 ? "\(Int(job.progress * 100))% · \(job.totalText)" : job.totalText)
                        .font(vFont(10.5))
                        .foregroundStyle(Palette.sub)
                    Spacer()
                    Text(job.speedText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Palette.sub)
                }
            case .done:
                Text("已收下 · \(job.totalText)，入库去了")
                    .font(vFont(10.5))
                    .foregroundStyle(Palette.ok.opacity(0.9))
            case .failed(let message):
                Text(message)
                    .font(vFont(10.5))
                    .foregroundStyle(Palette.danger.opacity(0.9))
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 11).fill(Palette.bgLift))
    }
}