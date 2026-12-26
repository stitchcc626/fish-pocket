import SwiftUI
import UIKit

struct PhoneRunnerDiagnosticsView: View {
    @Bindable var service: PhoneControlService
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var recentLogs: [PhoneControlService.LogEntry] {
        Array(service.logs.suffix(60).reversed())
    }

    var body: some View {
        List {
            Section("当前状态") {
                LabeledContent("阶段", value: service.phase.title)
                LabeledContent("Runner 版本", value: service.runnerVersion)
                LabeledContent("设备", value: service.deviceLabel)
                LabeledContent("回环耗时", value: service.latency.map { String(format: "%.0f ms", $0 * 1000) } ?? "—")
                if let last = service.lastCheckedAt {
                    LabeledContent("最近检测", value: last.formatted(date: .omitted, time: .standard))
                }
            }

            Section {
                ForEach(service.steps) { step in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(step.done ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(.subheadline)
                            Text(step.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("设置步骤")
            } footer: {
                Text("失败时会把截图和最近日志一起保存，便于复制诊断信息。")
            }

            Section("日志") {
                ForEach(recentLogs) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.message)
                            .font(.caption.monospaced())
                        Text(entry.date.formatted(date: .omitted, time: .standard))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                if service.logs.isEmpty {
                    Text("暂无日志").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Runner 诊断")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    UIPasteboard.general.string = service.diagnosticsText
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制诊断信息", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
        }
    }
}
