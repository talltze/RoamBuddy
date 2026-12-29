//
//  DiagnosticsView.swift
//  CarrierSwitch —— 实时环境诊断与 WQAccess 访问日志
//

import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @State private var copied = false

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 16) {
                    overviewCard
                    actionsCard
                    logCard
                    Text("所有诊断数据仅在本机生成，不会自动上传。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
        .navigationTitle("信息与诊断")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(copied ? "已复制" : "复制") {
                    CSHaptic.light()
                    UIPasteboard.general.string = model.diagnosticsText
                    copied = true
                }
            }
        }
    }

    private var overviewCard: some View {
        CSSectionCard(header: "当前运行环境") {
            VStack(alignment: .leading, spacing: 10) {
                if let status = model.status {
                    infoRow("文件访问", value: status.accessReady ? "已就绪" : "未就绪", tint: status.accessReady ? .green : .orange)
                    infoRow("调度策略", value: model.accessRoute.title)
                    infoRow("所选卡槽", value: "\(model.selectedSlot.title) · \(model.selectedSlot.linkName)")
                    infoRow("自动识别", value: model.autoDetectionMessage)
                    if !model.autoDetectionDetail.isEmpty {
                        infoRow("识别依据", value: model.autoDetectionDetail, monospaced: true)
                    }
                    infoRow("目录权限", value: "\(status.directoryModeString) · \(status.directoryMode & 0o222 == 0 ? "已锁定" : "可写")")
                    infoRow("链接类型", value: linkKindText(status.linkKind))
                    infoRow("卡1 真实指向", value: model.statusBySlot[1]?.linkTarget ?? "（空）", monospaced: true)
                    infoRow("卡2 真实指向", value: model.statusBySlot[2]?.linkTarget ?? "（空）", monospaced: true)
                    infoRow("worse_query", value: status.worseQueryAvailable ? "可用" : "不可用", tint: status.worseQueryAvailable ? .green : .secondary)
                    infoRow("App Group", value: status.appGroupIdentifier ?? "未声明/未提供", monospaced: true)
                    infoRow("hotd0g", value: status.hotdogStatus, monospaced: true)
                    infoRow("hotd0g 标记", value: carrierStateText(status.hotdogCarrierState), tint: status.hotdogCarrierState == 2 ? .green : .orange)
                    if let error = status.accessError, !error.isEmpty {
                        Divider().opacity(0.4)
                        Text(error)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在读取文件状态…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.4)
                infoRow("BundleLinks", value: CSCarrierBundleLinksPath, monospaced: true)
                infoRow("系统版本", value: "iOS \(UIDevice.current.systemVersion)")
                infoRow("重启状态", value: model.rebootStatusText)
            }
            .padding(16)
        }
    }

    private var actionsCard: some View {
        CSSectionCard(header: "排查工具") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        CSHaptic.soft()
                        model.refresh()
                    } label: {
                        Label(model.isRefreshing ? "检测中…" : "重新检测", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(model.isRefreshing)

                    Button {
                        CSHaptic.light()
                        model.presentFolderPicker()
                    } label: {
                        Label("选择中转文件夹", systemImage: "folder")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text("在 LiveContainer 中运行时，宿主进程自带真实 App Group，支持 worse_query（iOS 26.0–27.3 beta 1）；若系统已修补 worse_query，将自动回退 hotd0g（iOS 27+），此时只需在「我的 iPhone」下任选一个文件夹作 FileProvider 中转即可。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    private var logCard: some View {
        CSSectionCard(header: "WQAccess 运行日志（末尾 \(logTail.count) 字符）") {
            Text(logTail.isEmpty ? "（暂无日志）" : logTail)
                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        }
    }

    private var logTail: String {
        String(wq_log_text().suffix(6500))
    }

    private func infoRow(_ title: String, value: String, tint: Color? = nil, monospaced: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(monospaced ? .caption2.monospaced() : .footnote.weight(.medium))
                .foregroundStyle(tint ?? .primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func linkKindText(_ kind: CSLinkKind) -> String {
        switch kind {
        case .missing: return "不存在"
        case .symbolicLink: return "符号链接"
        case .directory: return "文件夹（非链接）"
        case .regularFile: return "普通文件（非链接）"
        default: return "其他"
        }
    }

    private func carrierStateText(_ state: Int) -> String {
        switch state {
        case 0: return "缺少中转标记"
        case 1: return "尚未验证"
        case 2: return "已就绪"
        default: return "未知"
        }
    }
}
