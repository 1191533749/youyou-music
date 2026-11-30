import SwiftUI

struct DeleteAccountView: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var mode = "grace"
    @State private var confirming = false
    @State private var done = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !done.isEmpty {
                        resultView
                    } else {
                        header
                        options
                        rules
                        confirmButton
                    }
                }
                .padding(20)
            }
            .navigationTitle("注销账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done.isEmpty ? "取消" : "关闭") { dismiss() }
                }
            }
            .alert("确认注销？", isPresented: $confirming) {
                Button("再想想", role: .cancel) {}
                Button("确认注销", role: .destructive) { submit() }
            } message: {
                Text(mode == "now"
                     ? "账号与全部数据将立即删除，邮箱立即释放，无法恢复。"
                     : "提交后 7 天内不再登录，账号将被永久删除；期间登录视为放弃注销。")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2).foregroundColor(.orange)
                Text("注销前请确认").font(.title3.bold())
            }
            Text("注销会删除你的悠悠账号、收藏的歌曲与自建歌单。该操作不可撤销，请谨慎选择。")
                .font(.footnote).foregroundColor(.secondary)
        }
    }

    private var options: some View {
        VStack(spacing: 12) {
            optionCard(id: "grace", title: "正常注销（推荐）",
                       desc: "提交后进入 7 天冷静期。7 天内未再次登录，账号与数据将被永久删除；期间登录即视为放弃注销。",
                       icon: "clock.arrow.circlepath")
            optionCard(id: "now", title: "立即注销",
                       desc: "账号与数据立即删除，邮箱立即释放，无法恢复。",
                       icon: "bolt.fill")
        }
    }

    private func optionCard(id: String, title: String, desc: String, icon: String) -> some View {
        Button { mode = id } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(mode == id ? .white : .orange)
                    .frame(width: 38, height: 38)
                    .background(mode == id ? Color.orange : Color.orange.opacity(0.12))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.bold()).foregroundColor(.primary)
                    Text(desc).font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: mode == id ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(mode == id ? .orange : .secondary)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.08)))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(mode == id ? Color.orange : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("注销规则").font(.headline)
            rule("注销前会校验账号登录状态；已下载的本地文件不会被删除。")
            rule("系统赠送的资产（活动赠送、补偿等）不予退还或折算。")
            rule("正常注销期间登录账号，即视为放弃注销，账号恢复正常。")
            rule("注销完成后，该邮箱可重新注册新的悠悠账号，此前数据无法找回。")
        }
    }

    private func rule(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(Color.secondary.opacity(0.5)).frame(width: 5, height: 5).padding(.top, 6)
            Text(text).font(.footnote).foregroundColor(.secondary)
        }
    }

    private var confirmButton: some View {
        Button {
            confirming = true
        } label: {
            HStack {
                if busy { ProgressView().tint(.white) }
                Text(busy ? "提交中…" : (mode == "now" ? "立即注销账号" : "提交注销申请"))
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.red)
            .foregroundColor(.white)
            .cornerRadius(14)
        }
        .disabled(busy)
    }

    private var resultView: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 40)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64)).foregroundColor(.green)
            Text(done).font(.headline).multilineTextAlignment(.center)
            Text("已退出登录。").font(.footnote).foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func submit() {
        busy = true
        Task {
            let ok = await session.deleteAccount(mode: mode)
            busy = false
            done = ok
                ? (mode == "now" ? "账号已注销，邮箱已释放" : "注销申请已登记，7 天后生效")
                : (session.error ?? "注销失败，请稍后再试")
        }
    }
}
