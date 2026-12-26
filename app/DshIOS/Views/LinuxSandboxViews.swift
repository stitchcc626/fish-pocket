import SwiftUI

/// Lightweight environment switch + status capsule shown above the workbench terminal.
struct TerminalEnvironmentStrip: View {
    @State private var store = LinuxSandboxStore.shared
    @AppStorage("linuxSandbox.onboardingDismissed") private var dismissed = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("执行环境", selection: Binding(
                    get: { store.preference },
                    set: { store.setPreference($0) }
                )) {
                    Text("智能路由").tag(LinuxSandboxStore.Preference.auto)
                    Text("原生").tag(LinuxSandboxStore.Preference.native)
                    Text("Linux").tag(LinuxSandboxStore.Preference.linux)
                }
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .frame(maxWidth: 190)
                .accessibilityLabel("终端执行环境")

                Spacer(minLength: 4)

                Button {
                    Task { await store.enableSandbox() }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(statusColor).frame(width: 6, height: 6)
                        Text(store.shortStateLabel).font(.caption2)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Linux 沙箱状态：\(store.stateLabel)")
            }
            .padding(.horizontal, 12)

            if !dismissed && store.phase == .disabled {
                firstUseCard
                    .padding(.horizontal, 12)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 6)
    }

    private var statusColor: Color {
        switch store.phase {
        case .ready: .green
        case .preparing: .orange
        case .needsRepair, .unavailable: .red
        case .disabled: .secondary
        }
    }

    private var firstUseCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "shippingbox.fill").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("原生更快，Linux 更全").font(.subheadline.weight(.semibold))
                    Text("apk、gcc、ssh 等完整 ARM64 Linux 命令可在 iSH 沙箱里运行。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button { dismissed = true } label: {
                    Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
            }
            Button {
                Task { await store.enableSandbox() }
            } label: {
                HStack(spacing: 6) {
                    if case .preparing(_, let message) = store.phase {
                        ProgressView().controlSize(.mini)
                        Text(message).font(.caption)
                    } else {
                        Image(systemName: "arrow.down.circle")
                        Text("启用 Linux 沙箱（约 24 MB）").font(.caption.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(store.isBusy)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Settings → 终端与沙箱.
struct LinuxSandboxSettingsView: View {
    @State private var store = LinuxSandboxStore.shared
    @State private var showResetConfirm = false
    @State private var backupURL: URL?
    @State private var showLogs = false

    var body: some View {
        List {
            Section("Linux 沙箱") {
                HStack(spacing: 12) {
                    Image(systemName: "cpu").font(.title3).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.stateLabel).font(.body.weight(.semibold))
                        Text(store.rootfsVersion).font(.caption).foregroundStyle(.secondary)
                        if case .preparing(let progress, let message) = store.phase {
                            ProgressView(value: progress)
                            Text(message).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(store.phase.isReady ? "重新检测" : "启用") {
                        Task { store.phase.isReady ? await store.refresh() : await store.enableSandbox() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(store.isBusy)
                }
                .padding(.vertical, 4)

                LabeledContent("默认环境", value: store.preference.displayName)
                LabeledContent("磁盘占用", value: store.formattedDiskUsage())
                LabeledContent("本机控制端口", value: "127.0.0.1:\(LinuxSandboxStore.controlPort)")
                LabeledContent("rootfs 版本", value: "Alpine 3.21 (aarch64)")
            }

            Section("环境默认值") {
                Picker("命令路由", selection: Binding(
                    get: { store.preference },
                    set: { store.setPreference($0) }
                )) {
                    ForEach(LinuxSandboxStore.Preference.allCases) { pref in
                        Text(pref.displayName).tag(pref)
                    }
                }
                Text("智能路由会保留原生快速路径；当命令原生缺失或需要完整 Linux 语义时自动转交 iSH。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("维护") {
                Button {
                    backupURL = store.backupRootfs()
                } label: {
                    LabeledContent("备份 rootfs") {
                        Text(backupURL == nil ? "立即备份" : "已备份")
                            .foregroundStyle(backupURL == nil ? .primary : .secondary)
                    }
                }
                .disabled(!store.phase.isReady)

                Button("备份后重置") { showResetConfirm = true }
                    .foregroundStyle(.red)
                    .disabled(store.phase == .disabled)
                Button("一键修复") { Task { await store.repair() } }
                    .disabled(store.isBusy)
                Button("查看运行日志") { showLogs = true }
            }

            if let error = store.lastError {
                Section("最近错误") {
                    Text(error).font(.footnote).foregroundStyle(.red)
                    Button("复制诊断信息") {
                        copyToPasteboard(store.diagnosticsText)
                    }
                }
            }
        }
        .statsPage("linux-sandbox")
        .navigationTitle("终端与沙箱")
        .task { await store.refresh() }
        .sheet(isPresented: $showLogs) {
            NavigationStack {
                ScrollView {
                    Text(store.logs.map { "\($0.time) \($0.message)" }.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("Linux 沙箱日志")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("完成") { showLogs = false }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("复制") { copyToPasteboard(store.diagnosticsText) }
                    }
                }
            }
        }
        .confirmationDialog("重置 Linux 沙箱？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("备份并重置", role: .destructive) {
                backupURL = store.backupRootfs()
                Task { await store.resetSandbox() }
            }
            Button("直接重置", role: .destructive) {
                Task { await store.resetSandbox() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会停止 iSH 内核并删除已解压的 rootfs；之后可重新启用。")
        }
    }
}

func copyToPasteboard(_ text: String) {
    UIPasteboard.general.string = text
}
