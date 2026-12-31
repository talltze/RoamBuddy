//
//  BackupViews.swift
//  RoamBuddy（漫游助手）—— Tab 2：双卡快照总览、时间线备份库与应急重置中心
//

import SwiftUI

private enum CSBackupAlert: Identifiable {
    case restore(CSBackupItem, CarrierSlot)
    case delete(CSBackupItem, CarrierSlot)
    case cleanAllOld([(CarrierSlot, [CSBackupItem])])
    case restoreStock(CarrierTarget, CarrierSlot)
    case resetAll
    case error(ModelAlert)

    var id: String {
        switch self {
        case .restore(let item, let slot): return "restore-\(slot.rawValue)-\(item.name)"
        case .delete(let item, let slot): return "delete-\(slot.rawValue)-\(item.name)"
        case .cleanAllOld: return "clean-all-old"
        case .restoreStock(let target, let slot): return "stock-\(slot.rawValue)-\(target.rawValue)"
        case .resetAll: return "reset-all-carrier-configs"
        case .error(let alert): return "error-\(alert.id)"
        }
    }
}

private struct CSSlotBackupEntry: Identifiable {
    let slot: CarrierSlot
    let item: CSBackupItem
    var id: String { "\(slot.rawValue)-\(item.name)" }
}

struct BackupManagementView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    let isRootTab: Bool
    @State private var stockTargetSlot: CarrierSlot
    @State private var activeAlert: CSBackupAlert?
    @State private var didSyncInitialSlot = false

    init(initialSlot: CarrierSlot = .two, isRootTab: Bool = false) {
        self.isRootTab = isRootTab
        _stockTargetSlot = State(initialValue: initialSlot)
    }

    private var allEntries: [CSSlotBackupEntry] {
        var list: [CSSlotBackupEntry] = []
        for slot in CarrierSlot.allCases {
            for item in model.backups(for: slot) {
                list.append(CSSlotBackupEntry(slot: slot, item: item))
            }
        }
        return list.sorted { lhs, rhs in
            if lhs.item.savedAt != rhs.item.savedAt {
                return lhs.item.savedAt > rhs.item.savedAt
            }
            if lhs.slot.rawValue != rhs.slot.rawValue {
                return lhs.slot.rawValue < rhs.slot.rawValue
            }
            return lhs.item.name > rhs.item.name
        }
    }

    private var oldAutomaticBySlot: [(CarrierSlot, [CSBackupItem])] {
        CarrierSlot.allCases.compactMap { slot in
            let old = model.oldAutomaticBackups(for: slot)
            return old.isEmpty ? nil : (slot, old)
        }
    }

    private var totalOldAutomaticCount: Int {
        oldAutomaticBySlot.reduce(0) { $0 + $1.1.count }
    }

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 18) {
                    dualSimOverviewStrip
                    backupVaultSection
                    emergencyRecoverySection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .refreshable {
                CSHaptic.soft()
                model.refresh()
            }
        }
        .navigationTitle(isRootTab ? "备份恢复" : "备份与恢复")
        .navigationBarTitleDisplayMode(isRootTab ? .large : .inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    CSHaptic.soft()
                    model.refresh()
                } label: {
                    if model.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.isRefreshing || model.isWorking)
                .accessibilityLabel("刷新备份列表")
            }
        }
        .onAppear {
            if !didSyncInitialSlot {
                didSyncInitialSlot = true
                stockTargetSlot = model.selectedSlot
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .restore(let item, let slot):
                let desc = CarrierDescriptor.describe(item.target)
                return Alert(
                    title: Text("恢复 \(slot.title) 备份？"),
                    message: Text("\(slot.title)（\(slot.linkName)）将恢复指向 \(desc.summaryLabel)。当前链接会另存为新的自动备份，重启 iPhone 后生效。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .default(Text("确认恢复")) {
                        model.restoreBackup(named: item.name, slot: slot)
                    }
                )
            case .delete(let item, let slot):
                let desc = CarrierDescriptor.describe(item.target)
                return Alert(
                    title: Text("删除这份备份？"),
                    message: Text("将永久删除 \(slot.title) 指向 \(desc.summaryLabel) 的备份符号链接，当前生效配置不受影响。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("删除")) {
                        performDelete([item], slot: slot)
                    }
                )
            case .cleanAllOld(let groups):
                let total = groups.reduce(0) { $0 + $1.1.count }
                return Alert(
                    title: Text("清理 \(total) 份旧的自动备份？"),
                    message: Text("每个卡槽均会保留最新一份自动备份，手工备份与当前生效配置不受影响。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("清理")) {
                        performDeleteGroups(groups)
                    }
                )
            case .restoreStock(let target, let slot):
                return Alert(
                    title: Text("手动恢复 \(slot.title) 为 \(target.title)？"),
                    message: Text("将把 \(slot.title)（\(slot.linkName)）直接指向 \(target.title) 原厂配置（\(target.code)），当前链接会自动保留备份。重启 iPhone 后生效。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .default(Text("确认恢复")) {
                        model.restoreToStockTarget(target, slot: slot)
                    }
                )
            case .resetAll:
                return Alert(
                    title: Text("确认还原所有配置？"),
                    message: Text("将清空以下三个文件夹内的全部文件（不会删除这三个文件夹本身，并自动解锁目录权限）：\n\n• /var/mobile/Library/Carrier Bundles/BundleLinks\n• /var/mobile/Library/Carrier Bundles/Library/Preferences\n• /var/mobile/Library/Carrier Bundles/Overlay\n\n删除完成后必须重启 iPhone，系统将重新生成原厂运营商配置。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("清空并还原")) {
                        model.resetAllCarrierConfigs()
                    }
                )
            case .error(let problem):
                return Alert(
                    title: Text(problem.title),
                    message: Text(problem.message),
                    dismissButton: .default(Text("知道了"))
                )
            }
        }
    }

    // MARK: - 1. 顶部双卡快照总览条（一眼掌握双卡当前指向与备份数）

    private var dualSimOverviewStrip: some View {
        HStack(spacing: 10) {
            ForEach(CarrierSlot.allCases) { slot in
                slotSnapshotTile(slot)
            }
        }
    }

    private func slotSnapshotTile(_ slot: CarrierSlot) -> some View {
        let desc = model.descriptor(for: slot)
        let count = model.backups(for: slot).count
        let isDataSlot = model.autoDetectedSlot == slot
        let hasBackups = count > 0

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Text(slot.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(hasBackups ? Color.blue : Color.secondary)

                if isDataSlot {
                    Text("数据卡")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.15), in: Capsule())
                }

                Spacer(minLength: 0)

                Text("\(count) 份")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(hasBackups ? Color.blue : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background((hasBackups ? Color.blue : Color.secondary).opacity(0.12), in: Capsule())
            }

            HStack(spacing: 8) {
                CSCarrierLogoBadge(
                    resourceName: desc.logoResourceName,
                    fallbackSystemName: desc.iconName,
                    fallbackColors: (desc.code == "315010" || desc.code == "NonPublicNetwork")
                        ? [CarrierTarget.nonPublic.accent, CarrierTarget.nonPublic.accent.opacity(0.72)]
                        : [.blue, .indigo],
                    size: 28
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(desc.fullName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Text(desc.code)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .csGlassSurface(cornerRadius: 20, interactive: false)
    }

    // MARK: - 2. 统一备份库（有备份按时间倒序带卡槽徽标展示，无备份单张精炼空态卡）

    private var backupVaultSection: some View {
        let entries = allEntries

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("历史备份")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.primary)

                Text("共 \(entries.count) 份")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                Spacer(minLength: 4)

                if totalOldAutomaticCount > 0 {
                    Button {
                        CSHaptic.warning()
                        activeAlert = .cleanAllOld(oldAutomaticBySlot)
                    } label: {
                        Label("清理旧备份 (\(totalOldAutomaticCount))", systemImage: "trash")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isWorking)
                }
            }
            .padding(.horizontal, 4)

            if entries.isEmpty {
                unifiedEmptyVaultCard
            } else {
                VStack(spacing: 10) {
                    ForEach(entries) { entry in
                        backupRowCard(entry.item, slot: entry.slot)
                    }
                }
            }
        }
    }

    private var unifiedEmptyVaultCard: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.10))
                    .frame(width: 42, height: 42)
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.blue.opacity(0.8))
            }
            Text("暂无历史备份")
                .font(.subheadline.weight(.bold))
            Text("在首页切换任意卡槽配置时，原符号链接会自动按卡1 / 卡2 隔离保存在这里，随时可一键回滚。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
        .csGlassSurface(cornerRadius: 22, interactive: false)
    }

    private func backupRowCard(_ item: CSBackupItem, slot: CarrierSlot) -> some View {
        let desc = CarrierDescriptor.describe(item.target)
        let isRecorded = model.backupRecord(for: slot)?.name == item.name
        let slotColor: Color = (slot == .one) ? .blue : .indigo

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 11) {
                CSCarrierLogoBadge(
                    resourceName: desc.logoResourceName,
                    fallbackSystemName: desc.iconName,
                    fallbackColors: (desc.code == "315010" || desc.code == "NonPublicNetwork")
                        ? [CarrierTarget.nonPublic.accent, CarrierTarget.nonPublic.accent.opacity(0.72)]
                        : [.blue, .indigo],
                    size: 36
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        badge(slot.title, color: slotColor)
                        Text(desc.fullName)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if isRecorded {
                            badge("最新", color: .teal)
                        } else if !item.automatic {
                            badge("手工", color: .secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(desc.code)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if item.savedAt > 0 {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(formattedDate(item.savedAt))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Spacer(minLength: 4)

                Button {
                    CSHaptic.light()
                    activeAlert = .restore(item, slot)
                } label: {
                    Text("恢复")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
                .controlSize(.small)
                .disabled(model.isWorking)

                Button(role: .destructive) {
                    CSHaptic.warning()
                    activeAlert = .delete(item, slot)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red.opacity(0.85))
                        .frame(width: 30, height: 30)
                        .background(Color.red.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.isWorking)
                .accessibilityLabel("删除备份")
            }

            Text(item.name)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(14)
        .csGlassSurface(cornerRadius: 22, interactive: false)
    }

    // MARK: - 3. 应急恢复与彻底重置（层次分明：折叠单卡原厂恢复 + 独立彻底还原警示卡）

    private var emergencyRecoverySection: some View {
        let accessReady = model.status?.accessReady == true
        let slotReady = model.statusBySlot[stockTargetSlot.rawValue]?.accessReady == true
            && model.statusBySlot[stockTargetSlot.rawValue]?.linkKind == .symbolicLink

        return VStack(alignment: .leading, spacing: 11) {
            Text("应急恢复")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)

            // Card A: 单卡原厂恢复（常态化展开，不支持收起）
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    CSIconBadge(systemName: "arrow.counterclockwise", colors: [.teal, .blue], size: 28)
                    Text("无备份时手动恢复原厂配置")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }

                Picker("恢复目标卡槽", selection: $stockTargetSlot) {
                    ForEach(CarrierSlot.allCases) { slot in
                        Text("目标：\(slot.title)").tag(slot)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    ForEach(CarrierTarget.stockRestoreTargets) { target in
                        let isActive = model.isTargetActive(target, on: stockTargetSlot)
                        let accent = target == .cmhk ? CSAPNPreset.cmhk.accent : CSAPNPreset.ctmPostpaid.accent
                        Button {
                            CSHaptic.light()
                            activeAlert = .restoreStock(target, stockTargetSlot)
                        } label: {
                            HStack(spacing: 10) {
                                CSCarrierLogoBadge(
                                    resourceName: target.logoResourceName,
                                    fallbackSystemName: target.iconName,
                                    fallbackColors: [accent, accent.opacity(0.72)],
                                    size: 34
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(target.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(target.code)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 11)
                            .padding(.horizontal, 12)
                            .background(accent.opacity(isActive ? 0.05 : 0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(accent.opacity(0.22), lineWidth: 0.7)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!slotReady || isActive || model.isWorking)
                        .opacity(isActive ? 0.55 : 1.0)
                    }
                }
            }
            .padding(15)
            .csGlassSurface(cornerRadius: 22, interactive: false)

            // Card B: 还原所有配置（独立警示玻璃卡，清晰列明 3 个清空目录并强调不删目录本身）
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    CSIconBadge(systemName: "arrow.counterclockwise.circle.fill", colors: [.red, .orange], size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("还原所有配置")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("清空以下 3 个目录内所有文件，保留目录本身")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text("需重启")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                }

                HStack(spacing: 6) {
                    dirChip("BundleLinks")
                    dirChip("Library/Preferences")
                    dirChip("Overlay")
                }

                Button {
                    CSHaptic.warning()
                    activeAlert = .resetAll
                } label: {
                    HStack(spacing: 7) {
                        if model.isWorking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "trash")
                        }
                        Text("清空 3 个目录并还原原厂")
                            .font(.subheadline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .disabled(!accessReady || model.isWorking)
            }
            .padding(15)
            .csGlassSurface(cornerRadius: 22, interactive: false, tint: Color.red.opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.7)
            }
        }
    }

    private func dirChip(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func performDelete(_ items: [CSBackupItem], slot: CarrierSlot) {
        model.deleteBackups(named: items.map(\.name), slot: slot) { problem in
            guard let problem else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                activeAlert = .error(problem)
            }
        }
    }

    private func performDeleteGroups(_ groups: [(CarrierSlot, [CSBackupItem])], index: Int = 0) {
        guard index < groups.count else { return }
        let (slot, items) = groups[index]
        model.deleteBackups(named: items.map(\.name), slot: slot) { problem in
            if let problem {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    activeAlert = .error(problem)
                }
                return
            }
            performDeleteGroups(groups, index: index + 1)
        }
    }

    private static let backupDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt
    }()

    private func formattedDate(_ timestamp: time_t) -> String {
        Self.backupDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }
}
