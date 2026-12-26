import SwiftUI
import UniformTypeIdentifiers

/// 「操控手机」状态中心：Fish Pocket 自研 Runner（WebDriverAgent 路线）的安装、配对、
/// 本机回环与诊断入口。不再依赖第三方 iCTRL；流程全部收在本页和设置页里。
struct PhoneControlView: View {
    @State private var service = PhoneControlService.shared
    @AppStorage(PhoneRecorder.enabledKey) private var recording = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var showWizard = false

    var body: some View { statsBody.statsPage("phone-control") }

    private var statusTint: Color {
        switch service.phase {
        case .connected: .green
        case .needsSetup, .needsPairing, .needsDDI: .orange
        case .failed: .red
        case .checking, .runnerMissing, .disconnected: .gray
        }
    }

    @ViewBuilder private var statsBody: some View {
        List {
            Section {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle().fill(statusTint.opacity(0.16)).frame(width: 40, height: 40)
                        Image(systemName: service.phase.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(statusTint)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Fish Pocket Runner").font(.headline)
                        Text(service.phase.title).font(.subheadline).foregroundStyle(statusTint)
                    }
                    Spacer()
                    if service.state == .running {
                        Text("已连接").font(.caption.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(statusTint.opacity(0.14), in: Capsule())
                            .foregroundStyle(statusTint)
                    }
                }
                .padding(.vertical, 4)

                if service.phase != .connected {
                    Button {
                        showWizard = true
                        Task { await service.beginSetup() }
                    } label: {
                        Label(service.currentStepIndex > 0 ? "继续设置（第 \(min(service.currentStepIndex + 1, 5)) 步）" : "开始设置",
                              systemImage: "wand.and.stars")
                    }
                } else {
                    Button {
                        Task { await service.sendTestTask() }
                    } label: {
                        Label("发送测试任务", systemImage: "paperplane")
                    }
                }

                Button {
                    Task { await service.refresh() }
                } label: {
                    Label("重新检测", systemImage: "arrow.clockwise")
                }
                .disabled(service.isBusy)
            } header: {
                Text("服务状态")
            } footer: {
                Text(service.phase.detail)
            }
            .groupedRow()

            Section {
                capabilityRow("读取屏幕（OCR / 画面树）", icon: "text.viewfinder",
                              on: service.capabilities.screenReading)
                capabilityRow("点按、滑动与输入", icon: "hand.tap",
                              on: service.capabilities.input)
                capabilityRow("屏幕变化校验与失败重试", icon: "checkmark.shield",
                              on: service.capabilities.verification)
            } header: {
                Text("当前能力")
            }
            .groupedRow()

            Section {
                NavigationLink {
                    PhoneRunnerDiagnosticsView(service: service)
                } label: {
                    LabeledContent {
                        Text("\(service.logs.count) 条").foregroundStyle(.secondary)
                    } label: {
                        Label("诊断与日志", systemImage: "stethoscope")
                    }
                }
                if service.latency != nil {
                    LabeledContent("本机回环延迟") {
                        Text(String(format: "%.0f ms", service.latency! * 1000))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if let date = service.lastCheckedAt {
                    LabeledContent("上次检测") {
                        Text(date, style: .relative).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("本机回环 · 仅 127.0.0.1")
            } footer: {
                Text("Runner 只监听本机回环地址。远程访问默认关闭，可在 设置 → 操控手机 中调整。")
            }
            .groupedRow()

            Section {
                Toggle(isOn: $recording) {
                    Label("录下操作过程", systemImage: "record.circle")
                }
            } footer: {
                Text("智能体操作其他 App 时，把屏幕录下来，放在对话里那一轮的下面，可以倍速回看，也可以带 Fish Pocket 外框分享。录像只存在这台手机上，没有声音。")
            }
            .groupedRow()

            Section {
                infoBlock("先用本机能力", icon: "iphone",
                          text: "日历、提醒、通讯录、照片这类事，智能体会直接用本机能力去做。只有必须点开别的 App 时，才走 Runner。")
                infoBlock("截图会发给模型服务商", icon: "eye",
                          text: "智能体看到的其他 App 画面会随对话发给你选的模型服务商。付款、删除、钱包操作前会先问你；密码和验证码由你自己输入。")
                infoBlock("随时可以中止", icon: "lock",
                          text: "操作时顶部会显示状态，灵动岛和锁屏可完成审批，同时按住两个音量键即可中止当前任务。")
            } header: {
                Text("使用须知")
            }
            .groupedRow()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("操控手机")
        .navigationBarTitleDisplayMode(.inline)
        .task { await service.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await service.refresh() } }
        }
        .sheet(isPresented: $showWizard) {
            PhoneRunnerWizardView(service: service)
        }
    }

    @ViewBuilder private func capabilityRow(_ title: String, icon: String, on: Bool) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Image(systemName: on ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(on ? .green : .secondary)
        }
    }

    @ViewBuilder private func infoBlock(_ title: String, icon: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

extension PhoneControlService.Phase {
    var title: String {
        switch self {
        case .checking: "正在检测"
        case .runnerMissing: "等待安装 Runner"
        case .needsSetup(let step): "待完成第 \(min(step + 1, 5)) 步"
        case .needsPairing: "等待配对"
        case .needsDDI: "Developer Disk Image 未挂载"
        case .disconnected: "Runner 未回连"
        case .connected: "Runner 已连接"
        case .failed(let why): "检测失败：\(why)"
        }
    }

    var detail: String {
        switch self {
        case .checking: "正在通过 127.0.0.1:8200 联系本机 Runner。"
        case .runnerMissing: "先点「开始设置」，按步骤准备开发者模式、配对文件和 Runner。"
        case .needsSetup(let step): "点「继续设置」完成第 \(min(step + 1, 5)) 步；每一步都有明确的下一步。"
        case .needsPairing: "导入配对文件后，Runner 会自动挂载 Developer Disk Image。"
        case .needsDDI: "配对有效，但 Developer Disk Image 尚未挂载。点「重新检测」或按向导重试。"
        case .disconnected: "已找到配对文件，但 Runner 尚未回连。确认 Runner 正在运行后重新检测。"
        case .connected: "本机回环正常。智能体现在可以读取屏幕并执行点按、滑动和输入。"
        case .failed(let why): "最后一次操作没有成功：\(why)"
        }
    }

    var symbol: String {
        switch self {
        case .checking: "arrow.triangle.2.circlepath"
        case .runnerMissing: "shippingbox"
        case .needsSetup, .needsPairing, .needsDDI: "wrench.and.screwdriver"
        case .disconnected: "bolt.horizontal.circle"
        case .connected: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }
}

extension PhoneControlService {
    struct Capabilities {
        let screenReading: Bool
        let input: Bool
        let verification: Bool
    }

    var capabilities: Capabilities {
        Capabilities(
            screenReading: allowScreenshot || allowAppLaunch,
            input: allowTap || allowSwipe || allowInput,
            verification: true
        )
    }
}
