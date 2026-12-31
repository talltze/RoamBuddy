//
//  CustomCarrierPickerSheet.swift
//  RoamBuddy（漫游助手）—— 「自定义方案」纯净手动输入弹窗
//

import SwiftUI

struct CustomCarrierPickerSheet: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @Environment(\.dismiss) private var dismiss

    private struct QuickExample: Identifiable {
        let code: String
        let label: String
        var id: String { code }
    }

    private static let quickExamples: [QuickExample] = [
        QuickExample(code: "45403", label: "3 HK"),
        QuickExample(code: "45400", label: "CSL"),
        QuickExample(code: "45406", label: "SmarTone"),
        QuickExample(code: "45412", label: "CMHK"),
        QuickExample(code: "45501", label: "CTM"),
        QuickExample(code: "45507", label: "CTMO")
    ]

    @State private var manualInput: String = ""

    private var accent: Color { CarrierTarget.nonPublic.accent }

    private var trimmedManualInput: String {
        manualInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var inspectedEntry: CSCarrierBundleEntry? {
        guard !trimmedManualInput.isEmpty else { return nil }
        guard let primary = CSInspectCarrierBundleEntry(CSSystemCarrierBundlesPath, trimmedManualInput) else {
            return nil
        }
        if primary.probeStatus == .exists {
            return primary
        }
        if primary.probeStatus == .missing,
           !trimmedManualInput.hasSuffix(".bundle"),
           !trimmedManualInput.allSatisfy(\.isNumber),
           let withBundle = CSInspectCarrierBundleEntry(CSSystemCarrierBundlesPath, trimmedManualInput + ".bundle"),
           withBundle.probeStatus == .exists {
            return withBundle
        }
        return primary
    }

    private var applicableEntry: CSCarrierBundleEntry? {
        guard let entry = inspectedEntry else { return nil }
        switch entry.probeStatus {
        case .exists, .unverifiable:
            return entry
        case .invalid, .missing:
            return nil
        @unknown default:
            return nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CSAuroraCanvas()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        inputCard
                        quickExamplesSection
                        applySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
            }
            .navigationTitle("自定义配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        CSHaptic.soft()
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("应用") {
                        if let entry = applicableEntry {
                            applyEntry(entry)
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(applicableEntry == nil)
                }
            }
            .onAppear {
                if manualInput.isEmpty, let existing = model.customTarget {
                    manualInput = existing.name
                }
            }
        }
    }

    // MARK: - 输入与目标路径预览卡片

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("输入目标代码或系统 Bundle 名称")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("例如 45412、45501 或 ATT_US.bundle", text: $manualInput)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.done)
                    .onSubmit {
                        if let entry = applicableEntry {
                            applyEntry(entry)
                        }
                    }

                if !manualInput.isEmpty {
                    Button {
                        CSHaptic.soft()
                        manualInput = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent.opacity(trimmedManualInput.isEmpty ? 0.12 : 0.32), lineWidth: 0.9)
            }

            manualVerificationBox

            Text("支持输入 5–6 位数字代码（如 45412、45501）或系统内置 .bundle 名称；沙盒受限无法预检时仍可直接应用并写入目标指向。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .csGlassSurface(cornerRadius: 22, interactive: false)
    }

    @ViewBuilder
    private var manualVerificationBox: some View {
        if trimmedManualInput.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("请输入目标代码或系统内的 .bundle 名称")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if let entry = inspectedEntry {
            let custom = CustomCarrierTarget(entry: entry)
            switch entry.probeStatus {
            case .exists:
                let targetSuffix = entry.resolvedTarget.map { " → \($0)" } ?? ""
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.green)
                        Text("系统目录中存在 · \(custom.displayTitle)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.green)
                            .lineLimit(1)
                    }
                    Text("\(entry.fullPath)\(targetSuffix)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.green.opacity(0.24), lineWidth: 0.8)
                }

            case .unverifiable:
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                        Text("将指向目标 · \(custom.displayTitle)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                    Text(entry.fullPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(accent.opacity(0.24), lineWidth: 0.8)
                }

            case .missing, .invalid:
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                        Text("未在系统目录中找到此项（将阻止写入无效链接）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                    }
                    Text("\(entry.fullPath)（不存在）")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.26), lineWidth: 0.8)
                }

            @unknown default:
                EmptyView()
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                    Text("名称格式无效（不能包含斜杠、点前缀或路径符号）")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                }
                Text("\(CSSystemCarrierBundlesPath)/…")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.26), lineWidth: 0.8)
            }
        }
    }

    // MARK: - 常用原厂快捷填入（3×2 双行圆角格）

    private var quickExamplesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("常用原厂快捷填入")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], spacing: 8) {
                ForEach(Self.quickExamples) { example in
                    let isSelected = (trimmedManualInput == example.code)
                    Button {
                        CSHaptic.light()
                        manualInput = example.code
                    } label: {
                        VStack(spacing: 2) {
                            Text(example.label)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(isSelected ? accent : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(example.code)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 6)
                        .csGlassSurface(
                            cornerRadius: 15,
                            interactive: true,
                            tint: isSelected ? accent.opacity(0.15) : nil
                        )
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(accent.opacity(0.45), lineWidth: 1.0)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 底部确认按钮

    private var applySection: some View {
        VStack(spacing: 8) {
            Button {
                if let entry = applicableEntry {
                    applyEntry(entry)
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(manualApplyButtonTitle)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(accent)
            .disabled(applicableEntry == nil)

            Text("仅设为首页选中目标，回到首页点「切换」才会执行写入")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 4)
    }

    private var manualApplyButtonTitle: String {
        if let entry = applicableEntry {
            return "设为切换目标（\(entry.name)）"
        }
        if trimmedManualInput.isEmpty {
            return "请先输入目标代码"
        }
        if inspectedEntry?.probeStatus == .missing {
            return "目录中不存在该配置"
        }
        return "名称格式无效"
    }

    private func applyEntry(_ entry: CSCarrierBundleEntry) {
        CSHaptic.success()
        model.selectCustomTarget(CustomCarrierTarget(entry: entry))
        dismiss()
    }
}
