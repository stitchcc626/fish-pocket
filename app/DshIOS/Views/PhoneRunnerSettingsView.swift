import SwiftUI

/// 设置 → 手机 Runner: version, re-pair, remote access and removal.
struct PhoneRunnerSettingsView: View {
    @State private var service = PhoneControlService.shared
    @State private var showRemoveConfirm = false

    var body: some View {
        List {
            Section("Fish Pocket Runner") {
                LabeledContent("状态", value: service.stateLabel)
                LabeledContent("版本", value: service.runnerVersion)
                LabeledContent("设备", value: service.deviceLabel)
                LabeledContent("本机回环", value: "127.0.0.1:8200")
                if let latency = service.latency {
                    LabeledContent("最近延迟", value: String(format: "%.0f ms", latency * 1000))
                }
            }

            Section("配对与修复") {
                NavigationLink {
                    PhoneRunnerWizardView(service: service)
                } label: {
                    Label("重新走向导", systemImage: "wrench.and.screwdriver")
                }
                Button("重新检测 Runner") {
                    Task { await service.refresh() }
                }
                Button("清除配对并重新开始", role: .destructive) {
                    service.resetRunnerPairing()
                }
                .disabled(service.isBusy)
            }

            Section("远程访问") {
                Toggle("允许远程访问 Runner", isOn: Binding(
                    get: { service.allowRemoteAccess },
                    set: { service.allowRemoteAccess = $0 }
                ))
                Text("默认关闭。关闭后 Runner 只监听 127.0.0.1，只有本机的 Fish Pocket 可以连接。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("移除") {
                Button("移除 Runner", role: .destructive) { showRemoveConfirm = true }
                Text("会清除配对文件与 Runner 状态；已安装的 Runner 应用需在系统「描述文件与设备管理」里手动移除。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("诊断") {
                NavigationLink {
                    PhoneRunnerDiagnosticsView(service: service)
                } label: {
                    Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                }
                Button("复制诊断信息") {
                    UIPasteboard.general.string = service.diagnosticsText
                }
            }
        }
        .statsPage("phone-runner")
        .navigationTitle("手机 Runner")
        .confirmationDialog("移除 Runner？", isPresented: $showRemoveConfirm, titleVisibility: .visible) {
            Button("移除 Runner", role: .destructive) {
                service.resetRunnerPairing()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清除配对文件与 Runner 状态，之后可以重新走向导安装。")
        }
    }
}
