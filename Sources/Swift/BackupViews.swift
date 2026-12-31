//
//  BackupViews.swift
//  RoamBuddy（漫游助手）—— Tab 2：双卡纵向平铺备份恢复中心与原厂恢复
//

import SwiftUI

private enum CSBackupAlert: Identifiable {
    case restore(CSBackupItem, CarrierSlot)
    case delete(CSBackupItem, CarrierSlot)
    case cleanOld([CSBackupItem], CarrierSlot)
    case restoreStock(CarrierTarget, CarrierSlot)
    case error(ModelAlert)

    var id: String {
        switch self {
        case .restore(let item, let slot): return "restore-\(slot.rawValue)-\(item.name)"
        case .delete(let item, let slot): return "delete-\(slot.rawValue)-\(item.name)"
        case .cleanOld(_, let slot): return "clean-old-\(slot.rawValue)"
        case .restoreStock(let target, let slot): return "stock-\(slot.rawValue)-\(target.rawValue)"
        case .error(let alert): return "error-\(alert.id)"
        }
    }
}

struct BackupManagementView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    let isRootTab: Bool
    @State private var stockTargetSlot: CarrierSlot
    @State private var activeAlert: CSBackupAlert?
    @State private var didSyncInitialSlot = false
    @State private var showStockRestore = false

    init(initialSlot: CarrierSlot = .two, isRootTab: Bool = false) {
        self.isRootTab = isRootTab
        _stockTargetSlot = State(initialValue: initialSlot)
    }

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 18) {
                    slotBackupSection(for: .one)
                    slotBackupSection(for: .two)
                    manualStockRestoreCard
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
                let locked = model.isDirectoryLocked
                let modeText = model.status?.directoryModeString ?? "—"
                Button {
                    CSHaptic.light()
                    model.setBundleLinksLocked(!locked)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                            .font(.caption2.weight(.semibold))
                        Text(locked ? "已锁 \(modeText)" : modeText)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .fixedSize()
                    }
                    .foregroundStyle(locked ? Color.orange : Color.green)
                    .padding(.horizontal, 4)
                }
                .disabled(model.status?.accessReady != true || model.isWorking || model.isRefreshing)
                .accessibilityLabel("切换 BundleLinks 权限锁")
            }

            ToolbarSpacer(.fixed, placement: .topBarTrailing)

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
                    title: Text("恢复这个备份？"),
                    message: Text("\(slot.title) 的 \(slot.linkName) 将指向 \(desc.summaryLabel)。当前链接会另存为新的自动备份。重启 iPhone 后生效。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .default(Text("确认恢复")) {
                        model.restoreBackup(named: item.name, slot: slot)
                    }
                )
            case .delete(let item, let slot):
                let desc = CarrierDescriptor.describe(item.target)
                return Alert(
                    title: Text("删除这个备份？"),
                    message: Text("将永久删除指向 \(desc.summaryLabel) 的备份符号链接，当前生效配置不受影响。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("删除")) {
                        performDelete([item], slot: slot)
                    }
                )
            case .cleanOld(let items, let slot):
                return Alert(
                    title: Text("清理 \(items.count) 份旧的自动备份？"),
                    message: Text("\(slot.title) 仅保留最新一份自动备份，手工备份与当前配置不受影响。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("删除")) {
                        performDelete(items, slot: slot)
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
            case .error(let problem):
                return Alert(
                    title: Text(problem.title),
                    message: Text(problem.message),
                    dismissButton: .default(Text("知道了"))
                )
            }
        }
    }

    // MARK: - 单卡备份区块（卡1 与 卡2 纵向平铺）

    private func slotBackupSection(for slot: CarrierSlot) -> some View {
        let items = model.backups(for: slot)
        let oldAuto = model.oldAutomaticBackups(for: slot)
        let desc = model.descriptor(for: slot)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text("\(slot.title) 备份")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)

                if model.autoDetectedSlot == slot {
                    Text("数据卡")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.15), in: Capsule())
                }

                Text(desc.previewLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(items.count) 份")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            if items.isEmpty {
                emptySlotCard(for: slot)
            } else {
                if !oldAuto.isEmpty {
                    Button(role: .destructive) {
                        CSHaptic.warning()
                        activeAlert = .cleanOld(oldAuto, slot)
                    } label: {
                        Label("清理 \(slot.title) 旧的自动备份（\(oldAuto.count) 份）", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .disabled(model.isWorking)
                }

                ForEach(items, id: \.name) { item in
                    backupCard(item, slot: slot)
                }
            }
        }
    }

    private func emptySlotCard(for slot: CarrierSlot) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.secondary.opacity(0.55))
            Text("\(slot.title) 暂无历史备份")
                .font(.subheadline.weight(.bold))
            Text("完成一次\(slot.title)切换后，原来的 \(slot.linkName) 符号链接会自动保存在这里，随时可一键还原。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 20)
        .csGlassSurface(cornerRadius: 22, interactive: false)
    }

    private func backupCard(_ item: CSBackupItem, slot: CarrierSlot) -> some View {
        let desc = CarrierDescriptor.describe(item.target)
        let isRecorded = model.backupRecord(for: slot)?.name == item.name
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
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
                        Text(desc.fullName)
                            .font(.subheadline.weight(.semibold))
                        if isRecorded {
                            badge("应用备份", color: .teal)
                        } else if !item.automatic {
                            badge("手工备份", color: .secondary)
                        } else {
                            badge("自动备份", color: .blue)
                        }
                    }
                    Text("指向 · \(desc.code)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text(item.target)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    CSHaptic.warning()
                    activeAlert = .delete(item, slot)
                } label: {
                    Text("删除")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isWorking)

                Button {
                    CSHaptic.light()
                    activeAlert = .restore(item, slot)
                } label: {
                    Text("恢复")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
                .controlSize(.small)
                .disabled(model.isWorking)
            }
        }
        .padding(16)
        .csGlassSurface(cornerRadius: 22, interactive: false)
    }

    // MARK: - 无备份时手动恢复原厂配置（默认折叠，展开选卡槽 + 居中 CMHK / CTM）

    private var manualStockRestoreCard: some View {
        let slotReady = model.statusBySlot[stockTargetSlot.rawValue]?.accessReady == true
            && model.statusBySlot[stockTargetSlot.rawValue]?.linkKind == .symbolicLink

        return CSSectionCard(
            footer: "若历史备份已删除，可点此展开将对应卡槽切回原厂配置；如需解除目录锁，可直接点右上角切换 0555 锁状态。"
        ) {
            DisclosureGroup(isExpanded: $showStockRestore) {
                VStack(spacing: 11) {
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
                                    Text(target.title)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 10)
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
                .padding(.top, 12)
            } label: {
                HStack(spacing: 10) {
                    CSIconBadge(systemName: "arrow.counterclockwise", colors: [.teal, .blue], size: 28)
                    Text("无备份时手动恢复原厂配置")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .tint(.secondary)
            .padding(15)
        }
    }

    private func performDelete(_ items: [CSBackupItem], slot: CarrierSlot) {
        model.deleteBackups(named: items.map(\.name), slot: slot) { problem in
            guard let problem else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                activeAlert = .error(problem)
            }
        }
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
