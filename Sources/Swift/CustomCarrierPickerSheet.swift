//
//  CustomCarrierPickerSheet.swift
//  RoamBuddy（漫游助手）—— 「自定义方案」双模式配置弹窗（手动输入 PLMN + 浏览系统 Carrier Bundles 目录）
//

import SwiftUI

struct CustomCarrierPickerSheet: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @Environment(\.dismiss) private var dismiss

    private enum PickerTab: Int, CaseIterable, Identifiable {
        case manual = 0
        case browse = 1

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .manual: return "手动输入 PLMN"
            case .browse: return "系统目录列表"
            }
        }
    }

    private enum DirectoryFilter: Int, CaseIterable, Identifiable {
        case all = 0
        case plmn = 1
        case bundle = 2

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .all: return "全部"
            case .plmn: return "仅数字 PLMN"
            case .bundle: return "仅 .bundle"
            }
        }
    }

    private struct QuickExample: Identifiable {
        let code: String
        let label: String
        var id: String { code }
    }

    private static let quickExamples: [QuickExample] = [
        QuickExample(code: "45412", label: "CMHK"),
        QuickExample(code: "45501", label: "CTM"),
        QuickExample(code: "46003", label: "电信"),
        QuickExample(code: "46015", label: "广电"),
        QuickExample(code: "45400", label: "CSL"),
        QuickExample(code: "315010", label: "非公")
    ]

    @State private var activeTab: PickerTab = .manual
    @State private var manualInput: String = ""
    @State private var searchText: String = ""
    @State private var filter: DirectoryFilter = .all
    @State private var entries: [CSCarrierBundleEntry] = []
    @State private var isLoadingEntries = false
    @State private var didLoadEntries = false

    private var accent: Color { CarrierTarget.nonPublic.accent }

    private var trimmedManualInput: String {
        manualInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var verifiedManualEntry: CSCarrierBundleEntry? {
        guard !trimmedManualInput.isEmpty else { return nil }
        if let exact = CSInspectCarrierBundleEntry(CSSystemCarrierBundlesPath, trimmedManualInput) {
            return exact
        }
        if !trimmedManualInput.hasSuffix(".bundle") && !trimmedManualInput.allSatisfy(\.isNumber) {
            return CSInspectCarrierBundleEntry(CSSystemCarrierBundlesPath, trimmedManualInput + ".bundle")
        }
        return nil
    }

    private var filteredEntries: [CSCarrierBundleEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            switch filter {
            case .all: break
            case .plmn: if !entry.isNumericPLMN { return false }
            case .bundle: if entry.isNumericPLMN { return false }
            }
            guard !query.isEmpty else { return true }
            if entry.name.lowercased().contains(query) { return true }
            if let resolved = entry.resolvedTarget, resolved.lowercased().contains(query) { return true }
            let desc = CarrierDescriptor.describe(entry.fullPath)
            if desc.fullName.lowercased().contains(query) { return true }
            return false
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CSAuroraCanvas()

                VStack(spacing: 14) {
                    Picker("选择方式", selection: $activeTab) {
                        ForEach(PickerTab.allCases) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    if activeTab == .manual {
                        manualInputPane
                    } else {
                        systemDirectoryPane
                    }
                }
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
                    if activeTab == .manual {
                        Button("应用") {
                            if let entry = verifiedManualEntry {
                                applyEntry(entry)
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(verifiedManualEntry == nil)
                    } else {
                        Text(isLoadingEntries ? "读取中…" : "共 \(entries.count) 项")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onAppear {
                if manualInput.isEmpty, let existing = model.customTarget {
                    manualInput = existing.name
                }
                loadSystemEntriesIfNeeded()
            }
        }
    }

    // MARK: - 方式 1：手动输入 PLMN / Bundle 名

    private var manualInputPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("输入目标代码或 Bundle 名称")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        TextField("例如 45412、45501 或 ATT_US.bundle", text: $manualInput)
                            .font(.body.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .submitLabel(.done)
                            .onSubmit {
                                if let entry = verifiedManualEntry {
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

                    Text("将自动在 /System/Library/Carrier Bundles/iPhone/ 下核验目标是否真实存在，避免写入无效空链接。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .csGlassSurface(cornerRadius: 22, interactive: false)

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
                            Button {
                                CSHaptic.light()
                                manualInput = example.code
                            } label: {
                                HStack(spacing: 4) {
                                    Text(example.code)
                                        .font(.caption2.weight(.bold).monospaced())
                                    Text(example.label)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .padding(.horizontal, 6)
                                .csGlassCapsule(interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(spacing: 8) {
                    Button {
                        if let entry = verifiedManualEntry {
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
                    .disabled(verifiedManualEntry == nil)

                    Text("仅设为首页选中目标，回到首页点「切换」才会执行写入")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollEdgeEffectStyle(.soft, for: .vertical)
    }

    @ViewBuilder
    private var manualVerificationBox: some View {
        if trimmedManualInput.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("请输入 5–6 位 PLMN 代码或系统内的 .bundle 名称")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if let entry = verifiedManualEntry {
            let custom = CustomCarrierTarget(entry: entry)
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
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                    Text("未在系统目录中找到此项（将阻止写入无效链接）")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.orange)
                }
                Text("\(CSSystemCarrierBundlesPath)/\(trimmedManualInput)（不存在）")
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
        }
    }

    private var manualApplyButtonTitle: String {
        if let entry = verifiedManualEntry {
            return "设为切换目标（\(entry.name)）"
        }
        if trimmedManualInput.isEmpty {
            return "请先输入目标代码"
        }
        return "目录中不存在该配置"
    }

    // MARK: - 方式 2：浏览系统 Carrier Bundles 目录

    private var systemDirectoryPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 搜索框
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("搜索代码或 Bundle（如 454、455、460、HK）", text: $searchText)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                if !searchText.isEmpty {
                    Button {
                        CSHaptic.soft()
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .csGlassSurface(cornerRadius: 14, interactive: false)
            .padding(.horizontal, 16)

            // 筛选胶囊
            HStack(spacing: 8) {
                ForEach(DirectoryFilter.allCases) { item in
                    let active = (filter == item)
                    Button {
                        CSHaptic.light()
                        filter = item
                    } label: {
                        Text(item.title)
                            .font(.caption.weight(active ? .bold : .medium))
                            .foregroundStyle(active ? Color.white : Color.secondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                active ? accent : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)

            // 路径提示
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.caption2)
                Text(CSSystemCarrierBundlesPath)
                    .font(.caption2.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text("\(filteredEntries.count) 项")
                    .font(.caption2.monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)

            // 目录列表
            if isLoadingEntries {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在读取系统运营商配置目录…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(entries.isEmpty ? "无法读取系统运营商目录" : "没有匹配的配置项")
                        .font(.subheadline.weight(.semibold))
                    Text(entries.isEmpty ? "可在上方切换至「手动输入 PLMN」尝试直接校验。" : "尝试更换 PLMN 代码或英文关键词。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let list = filteredEntries
                        ForEach(Array(list.enumerated()), id: \.element.fullPath) { idx, entry in
                            bundleEntryRow(entry)
                            if idx < list.count - 1 {
                                CSRowDivider(leading: 58)
                            }
                        }
                    }
                    .csGlassSurface(cornerRadius: 22, interactive: false)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 26)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
            }
        }
    }

    private func bundleEntryRow(_ entry: CSCarrierBundleEntry) -> some View {
        let custom = CustomCarrierTarget(entry: entry)
        let desc = custom.descriptor
        let isSelected = model.customTarget?.path == entry.fullPath
        let subtitle: String = {
            if let resolved = entry.resolvedTarget, !resolved.isEmpty {
                return "→ \(resolved)"
            }
            return "原厂目录"
        }()

        return Button {
            applyEntry(entry)
        } label: {
            HStack(spacing: 11) {
                if let logo = desc.logoResourceName {
                    CSCarrierLogoBadge(
                        resourceName: logo,
                        fallbackSystemName: "antenna.radiowaves.left.and.right",
                        fallbackColors: [accent, accent.opacity(0.72)],
                        size: 32
                    )
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(accent.opacity(0.13))
                            .frame(width: 32, height: 32)
                        if entry.isNumericPLMN {
                            Text("#")
                                .font(.caption.weight(.bold).monospaced())
                                .foregroundStyle(accent)
                        } else {
                            Image(systemName: "shippingbox.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.name)
                            .font(.subheadline.weight(.bold).monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if custom.displayTitle != entry.name {
                            Text(custom.displayTitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(subtitle)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func applyEntry(_ entry: CSCarrierBundleEntry) {
        CSHaptic.success()
        model.selectCustomTarget(CustomCarrierTarget(entry: entry))
        dismiss()
    }

    private func loadSystemEntriesIfNeeded() {
        guard !didLoadEntries else { return }
        didLoadEntries = true
        isLoadingEntries = true
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = CSListCarrierBundles(CSSystemCarrierBundlesPath)
            DispatchQueue.main.async {
                self.entries = loaded
                self.isLoadingEntries = false
            }
        }
    }
}
