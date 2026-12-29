//
//  SettingsView.swift
//  RoamBuddy（漫游助手）—— Tab 3：设置、沙盒通道、外观、诊断、开源声明与自动更新
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @EnvironmentObject private var updater: CSUpdateChecker
    @AppStorage(CSAuroraTheme.storageKey) private var auroraThemeRaw = CSAuroraTheme.skyBlue.rawValue
    @AppStorage(CSUpdateChecker.autoCheckKey) private var autoCheckUpdates = true
    @State private var shareDiagnosticsURL: URL?
    @State private var showResetCacheConfirm = false

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            ScrollView {
                VStack(spacing: 18) {
                    brandSection
                    sandboxSection
                    appearanceSection
                    helpAndDiagnosticsSection
                    openSourceSection
                    updateSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .alert("重置沙盒访问缓存？", isPresented: $showResetCacheConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认重置") {
                model.resetAccessCache()
            }
        } message: {
            Text("用于修复 LiveContainer 共享 App Group 下 Library/Caches 异常，或重新建立 hotd0g XPC 会话。不会删除任何运营商配置或备份。")
        }
        .sheet(isPresented: Binding(
            get: { shareDiagnosticsURL != nil },
            set: { if !$0 { shareDiagnosticsURL = nil } }
        )) {
            if let url = shareDiagnosticsURL {
                CSShareSheet(items: [url])
            }
        }
    }

    // MARK: - 1. 品牌与仓库链接

    private var brandSection: some View {
        CSSectionCard(
            footer: "基于 campsv/CarrierSwitch (v1.5.0) 开源重构（GNU GPL v3.0），感谢原作者 campsv。核心切卡与 APN 生成纯本地运行，仅检查更新时请求 GitHub Releases，不收集隐私、不做遥测。"
        ) {
            HStack(spacing: 14) {
                CSAppLogoMark(size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(CSBrand.name)
                        .font(.title3.bold())
                    Text("\(CSBrand.englishName) · 版本 \(CSBrand.version)（Build \(CSBrand.build)）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Dual-SIM & SA Roaming · GPL-3.0")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)

            CSRowDivider(leading: 16)

            Link(destination: CSBrand.repoURL) {
                HStack(spacing: 12) {
                    CSGitHubIcon()
                    Text("GitHub 仓库")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(CSBrand.repoDisplay)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            CSRowDivider(leading: 55)

            Link(destination: CSBrand.upstreamURL) {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "arrow.triangle.branch", colors: [.blue, .indigo], size: 22)
                    Text("原项目")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(CSBrand.upstreamDisplay)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 2. 沙盒通道

    private var sandboxSection: some View {
        CSSectionCard(
            header: "沙盒通道",
            footer: model.accessRouteSummary
        ) {
            HStack(spacing: 12) {
                CSIconBadge(systemName: "bolt.shield.fill", colors: [.cyan, .blue])
                Text("访问策略")
                    .font(.body)
                Spacer(minLength: 8)
                Menu {
                    ForEach(CSAccessRouteChoice.allCases) { route in
                        Button {
                            CSHaptic.light()
                            model.setAccessRoute(route)
                        } label: {
                            if model.accessRoute == route {
                                Label(route.title, systemImage: "checkmark")
                            } else {
                                Text(route.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(model.accessRoute.shortTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.65))
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 11)

            CSRowDivider(leading: 55)

            HStack(spacing: 12) {
                let ready = model.status?.accessReady == true
                CSIconBadge(
                    systemName: "antenna.radiowaves.left.and.right",
                    colors: ready ? [.green, .mint] : [.orange, .yellow]
                )
                Text("当前状态")
                    .font(.body)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if model.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        CSPulseDot(color: ready ? .green : .orange, active: false)
                    }
                    Text(model.isRefreshing ? "检测中…" : (ready ? "已就绪" : "待授权"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(model.isRefreshing ? Color.secondary : (ready ? Color.green : Color.orange))
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            CSRowDivider(leading: 55)

            Button {
                CSHaptic.light()
                model.presentFolderPicker()
            } label: {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "folder.badge.gearshape", colors: [.indigo, .purple])
                    Text("设置 hotd0g 中转文件夹")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(carrierStateLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            CSRowDivider(leading: 55)

            Button {
                CSHaptic.light()
                showResetCacheConfirm = true
            } label: {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "wrench.and.screwdriver.fill", colors: [.orange, .pink])
                    Text("修复访问缓存（LiveContainer 排查）")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isWorking)
        }
    }

    private var carrierStateLabel: String {
        switch model.status?.hotdogCarrierState {
        case 2: return "已就绪"
        case 1: return "待验证"
        default: return "未设置"
        }
    }

    // MARK: - 3. 外观（静态极光折射色调）

    private var appearanceSection: some View {
        CSSectionCard(
            header: "外观",
            footer: "切换背景的静态极光折射色调；零模糊渲染、零常驻动画，不影响续航。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "paintpalette.fill", colors: [.pink, .orange])
                    Text("氛围光晕色调")
                        .font(.body)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    ForEach(CSAuroraTheme.allCases) { theme in
                        let selected = (auroraThemeRaw == theme.rawValue)
                        Button {
                            CSHaptic.light()
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                auroraThemeRaw = theme.rawValue
                            }
                        } label: {
                            VStack(spacing: 7) {
                                Circle()
                                    .fill(LinearGradient(
                                        colors: theme.colors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ))
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if selected {
                                            Circle()
                                                .strokeBorder(Color.primary, lineWidth: 2)
                                                .padding(-3)
                                        }
                                    }
                                Text(theme.title)
                                    .font(.caption2.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                selected ? Color.primary.opacity(0.075) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay {
                                if selected {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.65)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
        }
    }

    // MARK: - 4. 帮助与诊断

    private var helpAndDiagnosticsSection: some View {
        CSSectionCard(header: "帮助与诊断") {
            navRow("实时信息与诊断", icon: "waveform.path.ecg", colors: [.teal, .green]) {
                DiagnosticsView()
            }

            CSRowDivider(leading: 55)

            navRow("兼容性与 LiveContainer 指南", value: "iOS 26.0+", icon: "checkmark.shield.fill", colors: [.cyan, .blue]) {
                CompatibilityGuideView()
            }

            CSRowDivider(leading: 55)

            Button {
                CSHaptic.light()
                exportDiagnosticsFile()
            } label: {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "square.and.arrow.up", colors: [.indigo, .blue])
                    Text("导出诊断日志文本")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 5. 开源声明

    private var openSourceSection: some View {
        CSSectionCard(
            header: "开源声明",
            footer: "感谢 campsv (CarrierSwitch)、kolbicz (WQFiles)、lostfnm (hotd0g)、forcequitOS (worse_query) 等开源社区开发者。"
        ) {
            navRow("开源致谢与 GPL-3.0 许可", icon: "heart.text.square.fill", colors: [.pink, .red]) {
                CreditsView()
            }
        }
    }

    // MARK: - 6. 软件更新（设置页最底部）

    private var updateSection: some View {
        CSSectionCard(
            header: "软件更新",
            footer: "从 GitHub Releases 检查漫游助手新版本，支持一键下载最新 RoamBuddy.ipa。"
        ) {
            Button {
                CSHaptic.light()
                if let release = updater.availableRelease {
                    updater.presentedRelease = release
                } else {
                    Task { await updater.checkNow(silent: false) }
                }
            } label: {
                HStack(spacing: 12) {
                    CSIconBadge(systemName: "arrow.triangle.2.circlepath", colors: [.blue, .cyan])
                    Text("检查更新")
                        .font(.body)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    updateStatusTrailing
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(updater.isChecking)

            CSRowDivider(leading: 55)

            HStack(spacing: 12) {
                CSIconBadge(systemName: "bell.badge.fill", colors: [.cyan, .teal])
                Text("启动时自动检查更新")
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Toggle("启动时自动检查更新", isOn: $autoCheckUpdates)
                    .labelsHidden()
                    .tint(.cyan)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)

            if case .failed(let message) = updater.status {
                CSRowDivider(leading: 55)
                VStack(alignment: .leading, spacing: 6) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Link(destination: CSBrand.releasesURL) {
                        Label("直接前往 GitHub Releases 页面", systemImage: "arrow.up.right")
                            .font(.caption.weight(.medium))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 15)
                .padding(.vertical, 11)
            }
        }
    }

    @ViewBuilder
    private var updateStatusTrailing: some View {
        switch updater.status {
        case .idle:
            HStack(spacing: 4) {
                Text("v\(CSBrand.version)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("检查中…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .upToDate(_, let latest):
            Text("已是最新 \(latest)")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.green)
        case .available(let info):
            HStack(spacing: 4) {
                Text("发现新版 \(info.tagName)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.blue)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue)
            }
        case .failed:
            Text("重试")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.orange)
        }
    }

    private func navRow<Destination: View>(
        _ title: String,
        value: String? = nil,
        icon: String,
        colors: [Color],
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                CSIconBadge(systemName: icon, colors: colors)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func exportDiagnosticsFile() {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("RoamBuddy-Diagnostics.txt")
        do {
            try model.diagnosticsText.write(to: tmp, atomically: true, encoding: .utf8)
            shareDiagnosticsURL = tmp
        } catch {
            model.alert = ModelAlert(title: "导出失败", message: error.localizedDescription)
        }
    }
}

// MARK: - 兼容性与 LiveContainer 使用指南

struct CompatibilityGuideView: View {
    var body: some View {
        ZStack {
            CSAuroraCanvas()

            List {
                Section("系统与通道") {
                    LabeledContent("最低系统", value: "iOS 26.0")
                    LabeledContent("当前系统", value: "iOS \(UIDevice.current.systemVersion)")
                }

                Section("LiveContainer 与切换说明") {
                    tipRow("默认 IPA 留空 Entitlements", "LiveContainer 运行时会自动继承宿主真实的 App Group，无需额外签名权限即可同时兼容 worse_query（iOS 26.0–27.3 beta 1）与 hotd0g（iOS 27+）。")
                    tipRow("hotd0g 中转文件夹", "若走 hotd0g 通道时提示缺少中转标记，在「设置 → 设置 hotd0g 中转文件夹」中选择「我的 iPhone」下的任意文件夹即可。")
                    tipRow("基带配置推荐", "高通基带优先使用 NonPublic（NonPublicNetwork.bundle）；Apple C 系列自研基带优先选择中国移动（CMHK / CTM 适用）或中国联通（CTM 适用）。如需在无备份时手动切回原厂配置，可在「备份恢复」页底部展开操作。")
                    tipRow("0555 目录锁与自动备份", "切换后自动锁定 BundleLinks（0555）可防止重启后被 CommCenter 覆盖回默认指向；原软链会自动按卡槽隔离备份，可随时在「备份恢复」页一键回滚。")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
        .navigationTitle("兼容性与指南")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func tipRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
