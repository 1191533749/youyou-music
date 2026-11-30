import SwiftUI

struct LoginView: View {
    @EnvironmentObject var session: Session
    @State private var email = ""
    @State private var code = ""
    @State private var sending = false
    @State private var countdown = 0
    @State private var message = ""
    @State private var agreed = false
    @State private var showAgreement = false

    var body: some View {
        ZStack {
            LightFlowingBackground()

            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "fish.fill")
                    .font(.system(size: 70))
                    .foregroundColor(.orange)
                    .shadow(color: .orange.opacity(0.35), radius: 16)
                Text("悠悠音乐")
                    .font(.largeTitle.bold())
                    .foregroundColor(.primary)
                Text("登录悠悠账号，收藏与歌单多设备同步")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                VStack(spacing: 12) {
                    TextField("邮箱", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .foregroundColor(.primary)
                        .padding()
                        .background(Color.white.opacity(0.92))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.08)))
                        .cornerRadius(12)

                    HStack(spacing: 10) {
                        TextField("6 位验证码", text: $code)
                            .keyboardType(.numberPad)
                            .foregroundColor(.primary)
                            .padding()
                            .background(Color.white.opacity(0.92))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.08)))
                            .cornerRadius(12)
                        Button(countdown > 0 ? "\(countdown)s" : "获取验证码") {
                            sendCode()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!agreed || sending || countdown > 0 || email.isEmpty)
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Button { agreed.toggle() } label: {
                            Image(systemName: agreed ? "checkmark.square.fill" : "square")
                                .font(.system(size: 18))
                                .foregroundColor(agreed ? .orange : .secondary)
                        }
                        .buttonStyle(.plain)
                        Text("我已阅读并同意《用户协议》与《隐私政策》")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .onTapGesture { showAgreement = true }
                        Spacer()
                    }

                    Button {
                        login()
                    } label: {
                        Text("登录")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(agreed ? Color.orange : Color.gray.opacity(0.4))
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(!agreed || email.isEmpty || code.isEmpty || session.busy)

                    Text("没有账号？首次登录会自动创建悠悠账号")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 28)

                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundColor(.orange)
                }

                Spacer()
                Spacer()
            }
        }
        .sheet(isPresented: $showAgreement) { agreementSheet }
    }

    private var agreementSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("悠悠音乐用户协议与隐私政策").font(.title3.bold())
                    Text("更新日期：2026-11-29").font(.caption).foregroundColor(.secondary)

                    Text("一、协议接受").font(.headline)
                    Text("你在登录页勾选同意并完成登录，即表示你已阅读并同意本协议全部内容。若不同意，请停止使用本应用。")

                    Text("二、账号与登录").font(.headline)
                    Text("悠悠音乐使用自建悠悠账号体系，以邮箱验证码作为唯一登录方式，不设密码。首次使用同一邮箱登录时系统自动创建悠悠账号。邮箱仅用于发送登录验证码与账号找回，不用于营销推送。")

                    Text("三、我们收集的数据").font(.headline)
                    Text("账号数据：邮箱、昵称、头像、注册与最后登录时间。\n业务数据：收藏的歌曲、自建歌单。\n设备数据：仅在应用内开启「收集日志」时，上传匿名异常日志（不含账号、歌单与个人路径）。\n以上账号与业务数据用于多设备同步，保存在悠悠音乐自有服务器。")

                    Text("四、我们不做的事").font(.headline)
                    Text("不上传、不读取你设备上的本地音乐文件；不向第三方出售或共享你的邮箱；不接入第三方广告与统计 SDK。")

                    Text("五、内容与版权").font(.headline)
                    Text("应用内的音频、封面与歌词来自第三方平台，版权归各自权利人所有。本应用仅供个人学习与试听，请勿用于商业传播或二次分发。")

                    Text("六、行为规范").font(.headline)
                    Text("使用「一起听」聊天、评论等功能时，不得发布违法违规、色情低俗、赌博诈骗、人身攻击、广告链接或他人联系方式等内容。违规内容将被删除，情节严重者账号将被停用。")

                    Text("七、账号注销").font(.headline)
                    Text("你可以在「我的 → 设置 → 注销账号」中申请注销。默认采用正常注销：申请后 7 天内若未再次登录，账号与数据将被永久删除；期间登录视为放弃注销。若选择立即注销，邮箱将立即释放，账号数据即刻清空且不可恢复。注销前会检查账号状态与余额，系统赠送的资产不予退还。")

                    Text("八、数据安全").font(.headline)
                    Text("账号令牌仅在登录设备本地加密保存；服务器对敏感配置与密钥单独存储。若发生数据安全事件，我们会通过应用内公告告知。")

                    Text("九、协议更新").font(.headline)
                    Text("本协议可能随功能变化更新，更新后会在登录页与本页面展示。继续使用即视为接受更新后的协议。")

                    Text("十、联系方式").font(.headline)
                    Text("如有疑问、投诉或数据删除请求，可通过官网 yy.ytw.asia 公布的客服渠道联系开发者。")
                }
                .font(.footnote)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("用户协议")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { showAgreement = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("同意") { agreed = true; showAgreement = false }
                }
            }
        }
    }

    private func sendCode() {
        sending = true
        Task { @MainActor in
            do {
                let ttl = try await session.sendCode(email)
                let mins = max(1, ttl / 60)
                message = "验证码已发送，\(mins) 分钟内有效。"
                countdown = 60
                startCountdown()
            } catch {
                message = error.localizedDescription
            }
            sending = false
        }
    }

    private func startCountdown() {
        Task { @MainActor in
            while countdown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if countdown > 0 { countdown -= 1 }
            }
        }
    }

    private func login() {
        message = ""
        Task { await session.login(email, code) }
    }
}

struct LightFlowingBackground: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            Color.white
            Circle()
                .fill(Color(red: 1.0, green: 0.62, blue: 0.35).opacity(0.55))
                .frame(width: 380, height: 380)
                .blur(radius: 90)
                .offset(x: -120 + sin(phase) * 80, y: -280 + cos(phase * 0.9) * 60)
            Circle()
                .fill(Color(red: 0.98, green: 0.55, blue: 0.60).opacity(0.50))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: 150 + cos(phase * 1.2) * 70, y: -40 + sin(phase * 1.1) * 80)
            Circle()
                .fill(Color(red: 0.55, green: 0.62, blue: 1.0).opacity(0.45))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -60 + sin(phase * 1.6) * 70, y: 320 + cos(phase * 0.8) * 60)
            Circle()
                .fill(Color(red: 0.55, green: 0.90, blue: 0.75).opacity(0.40))
                .frame(width: 260, height: 260)
                .blur(radius: 80)
                .offset(x: 120 + cos(phase * 1.9) * 50, y: 420 + sin(phase * 1.4) * 40)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 7).repeatForever(autoreverses: true)) {
                phase = .pi
            }
        }
    }
}
