import SwiftUI


// MARK: - 5-step setup wizard

struct PhoneRunnerWizardView: View {
    @Bindable var service: PhoneControlService
    @Environment(\.dismiss) private var dismiss
    @State private var showFileImporter = false
    @State private var showDiagnostics = false

    private var current: Int { min(service.currentStepIndex, service.steps.count - 1) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ProgressView(value: Double(service.steps.filter(\.done).count), total: Double(service.steps.count))
                        Text(service.progressText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ForEach(service.steps) { step in
                        Button {
                            service.currentStepIndex = step.id
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: step.done ? "checkmark.circle.fill" : "\(step.id + 1).circle\(step.id == current ? ".fill" : "")")
                                    .foregroundStyle(step.done ? .green : (step.id == current ? .accentColor : .secondary))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.title)
                                        .font(.subheadline.weight(step.id == current ? .semibold : .regular))
                                    Text(step.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("设置向导")
                } footer: {
                    Text("任何一步都可以跳过或稍后回来，不会走进死胡同。")
                }

                Section {
                    stepDetail(service.steps[current])
                } header: {
                    Text("第 \(current + 1) 步 · \(service.steps[current].title)")
                }

                Section("诊断") {
                    Button {
                        showDiagnostics = true
                    } label: {
                        Label("查看诊断日志", systemImage: "doc.text.magnifyingglass")
                    }
                    Button {
                        Task { await service.refresh() }
                    } label: {
                        Label("重新检测 Runner", systemImage: "arrow.clockwise")
                    }
                    .disabled(service.isBusy)
                }
            }
            .navigationTitle("操控手机 · 开始设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.data, .propertyList, .json]) { result in
                if case .success(let url) = result {
                    service.importPairingFile(url)
                }
            }
            .sheet(isPresented: $showDiagnostics) {
                NavigationStack { PhoneRunnerDiagnosticsView(service: service) }
            }
        }
    }

    @ViewBuilder
    private func stepDetail(_ step: PhoneControlService.SetupStep) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(step.subtitle, systemImage: step.symbol)
                .font(.headline)
            Text(step.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            switch step.id {
            case 0:
                info("Fish Pocket 会检查设备架构、iOS 版本，以及本机 Runner 是否可达。")
                Button {
                    Task { await service.refresh() }
                } label: {
                    Label("开始检测", systemImage: "waveform.path.ecg")
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.isBusy)
            case 1:
                info("打开系统「开发者模式」后重启设备。Runner 已内置 UI 自动化声明，无需额外配置。")
                Button {
                    service.openDeveloperModeInstructions()
                } label: {
                    Label("打开系统设置", systemImage: "gearshape")
                }
                .buttonStyle(.borderedProminent)
                Button {
                    service.confirmDeveloperModeFromStatus()
                } label: {
                    Label("我已开启，重新检测", systemImage: "checkmark.circle")
                }
                .disabled(service.isBusy)
            case 2:
                info("用全能签安装 Runner 后，把随包附带的配对文件导入这里；Runner 会自动挂载 Developer Disk Image。")
                Button {
                    showFileImporter = true
                } label: {
                    Label("导入配对文件", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                if let status = service.status {
                    labeledState("DDI", status.ddiMounted == true ? "已挂载" : "未挂载")
                    labeledState("配对", status.pairing == true ? "有效" : "无效")
                } else {
                    Text("尚未收到 Runner 回报，导入后会自动重试。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await service.refresh() }
                } label: {
                    Label("重新检测", systemImage: "arrow.clockwise")
                }
            case 3:
                info("这一步不离开设备：向 127.0.0.1:8200 发一次自检请求，确认回环通道和心跳正常。")
                Button {
                    Task { _ = await service.runLoopbackSelfTest() }
                } label: {
                    Label("运行本机回环自检", systemImage: "bolt.horizontal.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.isBusy)
            default:
                info("读取当前屏幕并做一次本地 OCR（Vision），不点按、不改变系统状态。")
                Button {
                    Task { await service.sendTestTask() }
                } label: {
                    Label("发送测试任务", systemImage: "play.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(service.isBusy)
                if let result = service.testResult {
                    Text(result)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }

            HStack {
                if step.done {
                    Button {
                        service.currentStepIndex = min(current + 1, service.steps.count - 1)
                    } label: {
                        Label("下一步", systemImage: "arrow.right.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("重试这一步") {
                    Task { await service.retryCurrentStep() }
                }
                .buttonStyle(.bordered)
                .disabled(service.isBusy)
            }
        }
        .padding(.vertical, 4)
    }

    private func info(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func labeledState(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
            .font(.footnote)
    }
}
