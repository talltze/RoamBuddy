//
//  OperationSummaryView.swift
//  CarrierSwitch —— 切换 / 恢复结果液态玻璃汇总页
//

import SwiftUI

struct OperationSummaryView: View {
    let summary: OperationSummary
    @Environment(\.dismiss) private var dismiss

    private var accent: Color {
        switch summary.kind {
        case .switched: return .green
        case .restored: return .teal
        case .resetAll: return .orange
        }
    }

    private var iconName: String {
        switch summary.kind {
        case .switched: return "checkmark"
        case .restored: return "arrow.uturn.backward"
        case .resetAll: return "arrow.counterclockwise"
        }
    }

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 16)

                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.16))
                            .frame(width: 92, height: 92)
                        Circle()
                            .fill(LinearGradient(colors: [accent, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 68, height: 68)
                            .shadow(color: accent.opacity(0.35), radius: 16, y: 8)
                        Image(systemName: iconName)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(spacing: 8) {
                        Text(summary.title)
                            .font(.title.bold())
                        Text(summary.message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        if let before = summary.before {
                            detailRow(label: summary.kind == .restored ? "恢复前" : "切换前", value: before, emphasized: false)
                            HStack {
                                Spacer()
                                Image(systemName: "arrow.down")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tertiary)
                                Spacer()
                            }
                        }
                        detailRow(label: summary.kind == .resetAll ? "清理结果" : "当前指向", value: summary.after, emphasized: true)

                        if let mode = summary.directoryModeAfter {
                            Divider().opacity(0.4)
                            HStack {
                                Label("BundleLinks 权限", systemImage: summary.kind == .resetAll ? "lock.open.fill" : "lock.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(mode)
                                    .font(.caption.bold().monospaced())
                            }
                        }

                        if let backupName = summary.backupName {
                            Divider().opacity(0.4)
                            let blockTitle: String = {
                                switch summary.kind {
                                case .restored: return "使用的备份"
                                case .switched: return "已保存备份"
                                case .resetAll: return "已处理目录（目录本身均保留）"
                                }
                            }()
                            monoBlock(title: blockTitle, value: backupName)
                        }

                        if let savedCurrentAs = summary.savedCurrentAs {
                            Divider().opacity(0.4)
                            monoBlock(title: "恢复前链接另存为", value: savedCurrentAs)
                        }
                    }
                    .padding(18)
                    .csGlassSurface(cornerRadius: 24, interactive: false)

                    if !summary.warnings.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("注意事项")
                                    .font(.subheadline.weight(.semibold))
                                Text(summary.warnings.joined(separator: "\n"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(15)
                        .csGlassSurface(cornerRadius: 20, interactive: false, tint: Color.orange.opacity(0.12))
                    }

                    Label(summary.kind == .resetAll ? "请立即重启 iPhone 以重建原厂配置" : "请重启 iPhone 使新配置生效", systemImage: "power")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .csGlassCapsule(interactive: false, tint: Color.blue.opacity(0.14))

                    Button {
                        CSHaptic.light()
                        dismiss()
                    } label: {
                        Text("完成")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
    }

    private func detailRow(label: String, value: String, emphasized: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(emphasized ? .headline : .subheadline.weight(.medium))
                .foregroundStyle(emphasized ? .primary : .secondary)
            Spacer(minLength: 0)
        }
    }

    private func monoBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}
