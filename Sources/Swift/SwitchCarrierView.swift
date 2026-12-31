//
//  SwitchCarrierView.swift
//  RoamBuddy（漫游助手）—— Tab 1：双卡漫游配置切换与 APN 快捷入口
//

import SwiftUI

struct SwitchCarrierView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @EnvironmentObject private var updater: CSUpdateChecker
    @State private var showSwitchConfirm = false
    @State private var showRestoreConfirm = false
    @State private var showCustomPicker = false
    @State private var apnSheetPreset: CSAPNPreset?

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 14) {
                    statusCapsuleStrip

                    if let release = updater.homeBannerRelease {
                        updateBannerCard(release)
                    }

                    if model.needsRebootReminder {
                        rebootBanner
                    }

                    if let status = model.status, !status.accessReady {
                        accessRequiredCard(status)
                    }

                    dualSimStage
                    roamingProviderSection
                    executeSwitchSection
                    apnConfigSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .refreshable {
                CSHaptic.soft()
                model.refresh()
            }
        }
        .navigationTitle("漫游助手")
        .navigationBarTitleDisplayMode(.large)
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
                .accessibilityLabel("刷新状态")
            }
        }
        .alert("确认切换 \(model.selectedSlot.title) 配置？", isPresented: $showSwitchConfirm) {
            Button("取消", role: .cancel) {}
            Button("备份并切换") {
                model.performSwitch()
            }
        } message: {
            let lockDesc = model.lockAfterSwitch
                ? "切换完成后会自动锁定 BundleLinks（0555）防重启还原。"
                : "切换后保持当前目录权限不锁。"
            let autoUnlockNote = model.isDirectoryLocked ? "检测到目录已锁定，执行时将自动临时解锁。\n\n" : ""
            Text("\(autoUnlockNote)\(model.selectedSlot.title)（\(model.selectedSlot.linkName)）将由 \(model.currentDescriptor.summaryLabel) 切换为 \(model.selectedTargetTitle)（\(model.selectedTargetCode)）。\n\n原链接会自动备份；\(lockDesc)\n\n重启 iPhone 后生效。")
        }
        .sheet(item: $apnSheetPreset) { preset in
            APNProfileSheet(initialPreset: preset)
        }
        .sheet(isPresented: $showCustomPicker) {
            CustomCarrierPickerSheet()
        }
        .alert("一键恢复 \(model.selectedSlot.title) 备份？", isPresented: $showRestoreConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认恢复") {
                if let backup = model.activeBackup {
                    model.restoreBackup(named: backup.name, slot: model.selectedSlot)
                }
            }
        } message: {
            if let backup = model.activeBackup {
                let desc = CarrierDescriptor.describe(backup.target)
                Text("将把 \(model.selectedSlot.title) 恢复指向 \(desc.summaryLabel)。重启 iPhone 后生效。")
            }
        }
    }

    // MARK: - 1. 顶部实时胶囊栏（通道状态 + 一键 0555 目录锁）

    private var statusCapsuleStrip: some View {
        let ready = model.status?.accessReady == true
        let locked = model.isDirectoryLocked
        let modeText = model.status?.directoryModeString ?? "—"

        return HStack(spacing: 8) {
            NavigationLink {
                DiagnosticsView()
            } label: {
                HStack(spacing: 6) {
                    if model.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        CSPulseDot(color: ready ? .green : .orange, active: false)
                    }
                    Text(model.accessRouteBadgeText)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .csGlassCapsule(interactive: false, tint: (ready ? Color.green : Color.orange).opacity(0.14))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                CSHaptic.light()
                model.setBundleLinksLocked(!locked)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                        .font(.caption.weight(.semibold))
                    Text(locked ? "已锁 \(modeText)" : "已解锁 \(modeText)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(locked ? Color.orange : Color.green)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .csGlassCapsule(
                    interactive: false,
                    tint: (locked ? Color.orange : Color.green).opacity(0.14)
                )
            }
            .buttonStyle(.plain)
            .disabled(!ready || model.isWorking || model.isRefreshing)
            .accessibilityLabel("切换 BundleLinks 权限锁")
        }
    }

    // MARK: - 2. 可选横幅（发现新版 / 重启生效 / 通道授权）

    private func updateBannerCard(_ release: CSReleaseInfo) -> some View {
        HStack(spacing: 11) {
            CSIconBadge(systemName: "arrow.down.circle.fill", colors: [.blue, .cyan], size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("发现新版本 \(release.tagName)")
                    .font(.subheadline.weight(.semibold))
                Text("点击查看更新说明并下载最新 IPA")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("更新") {
                CSHaptic.light()
                updater.presentedRelease = release
            }
            .buttonStyle(.glassProminent)
            .controlSize(.mini)

            Button {
                CSHaptic.soft()
                updater.dismissBanner(for: release.tagName)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("忽略此版本提示")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .csGlassSurface(cornerRadius: 20, interactive: false, tint: Color.blue.opacity(0.13))
    }

    private var rebootBanner: some View {
        HStack(spacing: 11) {
            CSIconBadge(systemName: "power", colors: [.orange, .pink], size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("重启 iPhone 后生效")
                    .font(.subheadline.weight(.semibold))
                Text(model.rebootStatusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .csGlassSurface(cornerRadius: 20, interactive: false, tint: Color.orange.opacity(0.14))
    }

    private func accessRequiredCard(_ status: CSWorkspaceStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                CSIconBadge(systemName: "folder.badge.gearshape", colors: [.orange, .yellow], size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.directoryExists ? "尚未取得文件访问权限" : "找不到 BundleLinks 目录")
                        .font(.subheadline.weight(.semibold))
                    Text("若走 hotd0g 通道，点下方按钮进入「我的 iPhone」任一文件夹后，点右上角蓝色「打开」完成中转授权。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    CSHaptic.light()
                    model.presentFolderPicker()
                } label: {
                    Label("设置中转文件夹", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glassProminent)
                .controlSize(.small)

                Button {
                    CSHaptic.soft()
                    model.refresh()
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.isRefreshing)
            }
        }
        .padding(15)
        .csGlassSurface(cornerRadius: 22, interactive: false, tint: Color.orange.opacity(0.10))
    }

    // MARK: - 3. 双卡实时舞台

    private var dualSimStage: some View {
        HStack(spacing: 10) {
            ForEach(CarrierSlot.allCases) { slot in
                simCard(slot)
            }
        }
    }

    private func simCard(_ slot: CarrierSlot) -> some View {
        let selected = model.selectedSlot == slot
        let isDataSlot = model.autoDetectedSlot == slot
        let desc = model.descriptor(for: slot)
        let slotStatus = model.statusBySlot[slot.rawValue]
        let linkReady = slotStatus?.linkKind == .symbolicLink
        let accent: Color = selected ? .blue : .secondary

        return Button {
            CSHaptic.light()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                model.selectSlot(slot)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Text(slot.simLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selected ? Color.blue : Color.secondary)

                    if isDataSlot {
                        Text("数据卡")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                    }

                    Spacer(minLength: 0)

                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline)
                        .foregroundStyle(selected ? Color.blue : Color.secondary.opacity(0.35))
                }

                Text(desc.fullName)
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)

                HStack(spacing: 5) {
                    Circle()
                        .fill(linkReady ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 6, height: 6)
                    Text(linkReady ? desc.code : "待读取")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .csGlassSurface(
                cornerRadius: 22,
                interactive: false,
                tint: selected ? accent.opacity(0.16) : nil
            )
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.blue.opacity(0.38), lineWidth: 1.1)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }

    // MARK: - 4. 选择漫游提供商（2×2 完全对称网格）

    private var roamingProviderSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text("选择漫游提供商")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.primary)
                Text("选择漫游运营商前请确认所选运营商在当地提供 5G SA 漫游服务")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(CarrierTarget.nonPublic.accent)
                    Text("高通基带首选")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary.opacity(0.78))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(CarrierTarget.nonPublic.accent)
                    Text("自定义方案")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary.opacity(0.78))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 2)

            HStack(spacing: 10) {
                nonPublicCard
                customTargetCard
            }

            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.blue)
                Text("C 系列基带首选")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary.opacity(0.78))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, 3)

            compactProviderGrid(CarrierTarget.roamingProviderGridTargets)
        }
    }

    private func compactProviderGrid(_ targets: [CarrierTarget]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(targets) { target in
                let selected = model.selectedTarget == target
                let isActive = model.isTargetActive(target, on: model.selectedSlot)
                Button {
                    CSHaptic.light()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        model.selectTarget(target)
                    }
                } label: {
                    HStack(spacing: 8) {
                        CSCarrierLogoBadge(
                            resourceName: target.logoResourceName,
                            fallbackSystemName: target.iconName,
                            fallbackColors: [target.accent, target.accent.opacity(0.72)],
                            size: 34
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(target.title)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                                .allowsTightening(true)
                            Text(target.code)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if isActive {
                            activeCurrentBadge
                        } else {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.subheadline)
                                .foregroundStyle(selected ? target.accent : Color.secondary.opacity(0.35))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .csGlassSurface(
                        cornerRadius: 20,
                        interactive: true,
                        tint: selected ? target.accent.opacity(0.16) : nil
                    )
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(target.accent.opacity(0.45), lineWidth: 1.1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var nonPublicCard: some View {
        let target = CarrierTarget.nonPublic
        let selected = model.selectedTarget == target
        let isActive = model.isTargetActive(target, on: model.selectedSlot)

        return Button {
            CSHaptic.light()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                model.selectTarget(target)
            }
        } label: {
            HStack(spacing: 8) {
                CSIconBadge(systemName: target.iconName, colors: [target.accent, target.accent.opacity(0.72)], size: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(target.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .allowsTightening(true)
                    Text(target.code)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isActive {
                    activeCurrentBadge
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline)
                        .foregroundStyle(selected ? target.accent : Color.secondary.opacity(0.35))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .csGlassSurface(
                cornerRadius: 20,
                interactive: true,
                tint: selected ? target.accent.opacity(0.16) : nil
            )
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(target.accent.opacity(0.45), lineWidth: 1.1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var customTargetCard: some View {
        let target = CarrierTarget.custom
        let accent = target.accent
        let selected = model.selectedTarget == .custom && model.customTarget != nil
        let isActive = model.isTargetActive(.custom, on: model.selectedSlot)
        let titleText = model.customTarget?.displayTitle ?? "自定义配置"
        let subText = model.customTarget?.name ?? "手动 / 目录"

        return Button {
            CSHaptic.light()
            showCustomPicker = true
        } label: {
            HStack(spacing: 8) {
                CSIconBadge(systemName: target.iconName, colors: [accent, accent.opacity(0.72)], size: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .allowsTightening(true)
                    Text(subText)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isActive {
                    activeCurrentBadge
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .csGlassSurface(
                cornerRadius: 20,
                interactive: true,
                tint: selected ? accent.opacity(0.16) : nil
            )
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1.1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var activeCurrentBadge: some View {
        Text("当前")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(.green)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2.5)
            .background(Color.green.opacity(0.15), in: Capsule())
            .fixedSize()
    }

    // MARK: - 5. 执行切换

    private var executeSwitchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("执行切换")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Text(model.currentDescriptor.previewLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Image(systemName: "arrow.right")
                            .font(.caption2.bold())
                            .foregroundStyle(.tertiary)
                        Text(model.selectedTargetPreviewLabel)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(model.selectedTarget.accent)
                            .lineLimit(1)
                    }
                    .minimumScaleFactor(0.62)

                    Spacer(minLength: 6)

                    Toggle(isOn: Binding(
                        get: { model.lockAfterSwitch },
                        set: { model.setLockAfterSwitch($0) }
                    )) {
                        Text("切后锁 0555")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.green)
                    .fixedSize()
                }
                .padding(.horizontal, 4)

                HStack(spacing: 10) {
                    if let backup = model.activeBackup {
                        let prevDesc = CarrierDescriptor.describe(backup.target)
                        Button {
                            CSHaptic.light()
                            showRestoreConfirm = true
                        } label: {
                            VStack(spacing: 1) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.subheadline.weight(.semibold))
                                Text(prevDesc.shortName)
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(width: 68)
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.bordered)
                        .tint(.teal)
                        .disabled(model.isWorking)
                        .accessibilityLabel("恢复上次备份 \(prevDesc.summaryLabel)")
                    }

                    Button {
                        CSHaptic.light()
                        showSwitchConfirm = true
                    } label: {
                        HStack(spacing: 8) {
                            if model.isWorking {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            Text(model.switchButtonTitle)
                                .font(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(model.selectedTarget.accent)
                    .disabled(!model.canSwitch)
                }

                Text("自动备份并支持一键回滚")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .csGlassSurface(cornerRadius: 24, interactive: false)
        }
    }

    // MARK: - 6. APN 配置

    private var apnConfigSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("APN 配置")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    CSHaptic.light()
                    apnSheetPreset = .cmhk
                } label: {
                    HStack(spacing: 11) {
                        CSIconBadge(systemName: "doc.badge.gearshape.fill", colors: [.cyan, .blue], size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("APN 描述文件生成")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("在锁定运营商后没有 5G SA 或者无网络时使用")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    apnCarrierPill(
                        title: "CMHK",
                        logo: "CarrierLogoCMCC",
                        accent: CSAPNPreset.cmhk.accent
                    ) {
                        apnSheetPreset = .cmhk
                    }

                    apnCarrierPill(
                        title: "CTM",
                        logo: "CarrierLogoCTM",
                        accent: CSAPNPreset.ctmPostpaid.accent
                    ) {
                        apnSheetPreset = .ctmPostpaid
                    }

                    Button {
                        CSHaptic.light()
                        apnSheetPreset = .custom
                    } label: {
                        Text("更多 · 自定义")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CSAPNPreset.custom.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .padding(.horizontal, 8)
                            .background(CSAPNPreset.custom.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(CSAPNPreset.custom.accent.opacity(0.22), lineWidth: 0.7)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(15)
            .csGlassSurface(cornerRadius: 22, interactive: false)
        }
    }

    private func apnCarrierPill(title: String, logo: String, accent: Color, action: @escaping () -> Void) -> some View {
        Button {
            CSHaptic.light()
            action()
        } label: {
            HStack(spacing: 5) {
                CSCarrierLogoBadge(
                    resourceName: logo,
                    fallbackSystemName: "antenna.radiowaves.left.and.right",
                    fallbackColors: [accent, accent.opacity(0.7)],
                    size: 20
                )
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent.opacity(0.22), lineWidth: 0.7)
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }
}
