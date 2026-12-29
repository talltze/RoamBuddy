//
//  APNProfileSheet.swift
//  RoamBuddy（漫游助手）—— 液态玻璃 CMHK / CTM APN 描述文件生成与一键安装面板
//

import SwiftUI
import UIKit

extension CSAPNPreset {
    var iconName: String {
        switch self {
        case .cmhk: return "building.2.fill"
        case .ctmPostpaid: return "globe.asia.australia.fill"
        case .ctmPrepaid: return "simcard.fill"
        case .custom: return "slider.horizontal.3"
        }
    }

    var logoResourceName: String? {
        switch self {
        case .cmhk: return "CarrierLogoCMCC"
        case .ctmPostpaid, .ctmPrepaid: return "CarrierLogoCTM"
        case .custom: return nil
        }
    }

    var accent: Color {
        switch self {
        case .cmhk: return Color(red: 0.14, green: 0.48, blue: 0.98)
        case .ctmPostpaid: return Color(red: 0.88, green: 0.24, blue: 0.26)
        case .ctmPrepaid: return Color(red: 0.12, green: 0.62, blue: 0.68)
        case .custom: return Color(red: 0.44, green: 0.34, blue: 0.96)
        }
    }
}

struct APNProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var config: CSAPNProfileConfig
    @State private var showAdvanced = false
    @State private var showXMLPreview = false
    @State private var installBannerText: String?
    @State private var errorText: String?
    @State private var exportURL: URL?
    @State private var copiedXML = false

    init(initialPreset: CSAPNPreset = .cmhk) {
        _config = State(initialValue: CSAPNProfileConfig(preset: initialPreset))
    }

    private var previewProfile: CSGeneratedAPNProfile? {
        try? CSAPNProfileBuilder.build(config)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CSAuroraCanvas()

                ScrollView {
                    VStack(spacing: 16) {
                        presetGridSection
                        parametersSection
                        dualSimWarningCard

                        if let installBannerText {
                            installHintBanner(installBannerText)
                        }

                        if let errorText {
                            errorBanner(errorText)
                        }

                        actionsSection
                        xmlPreviewSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
            }
            .navigationTitle("APN 描述文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        CSHaptic.light()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { exportURL != nil },
                set: { if !$0 { exportURL = nil } }
            )) {
                if let url = exportURL {
                    CSShareSheet(items: [url])
                }
            }
        }
    }

    // MARK: - 1. 预设 2×2 卡片

    private var presetGridSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择运营商 APN 预设")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 8)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(CSAPNPreset.allCases) { preset in
                    let selected = config.preset == preset
                    Button {
                        CSHaptic.light()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            config.preset = preset
                            if preset != .custom {
                                config.apnName = preset.defaultAPN
                            } else if config.apnName == CSAPNPreset.cmhk.defaultAPN
                                        || config.apnName == CSAPNPreset.ctmPostpaid.defaultAPN
                                        || config.apnName == CSAPNPreset.ctmPrepaid.defaultAPN {
                                config.apnName = ""
                            }
                            errorText = nil
                            installBannerText = nil
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                CSCarrierLogoBadge(
                                    resourceName: preset.logoResourceName,
                                    fallbackSystemName: preset.iconName,
                                    fallbackColors: [preset.accent, preset.accent.opacity(0.72)],
                                    size: 32
                                )
                                Spacer(minLength: 0)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.body)
                                    .foregroundStyle(selected ? preset.accent : Color.secondary.opacity(0.35))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(preset.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Text(preset.defaultAPN.isEmpty ? "自由填写" : preset.defaultAPN)
                                .font(.caption2.weight(.semibold).monospaced())
                                .foregroundStyle(preset.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(preset.accent.opacity(0.12), in: Capsule())
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .csGlassSurface(
                            cornerRadius: 20,
                            interactive: true,
                            tint: selected ? preset.accent.opacity(0.16) : nil
                        )
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(preset.accent.opacity(0.45), lineWidth: 1.1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. APN 参数设置

    private var parametersSection: some View {
        CSSectionCard(
            header: "配置参数",
            footer: "使用固定 PayloadIdentifier（\(CSAPNProfileBuilder.rootPayloadIdentifier)）：切换 CMHK / CTM 重新安装时会自动原地覆盖旧版描述文件，避免冲突。"
        ) {
            HStack(spacing: 10) {
                Text("APN 名称")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 72, alignment: .leading)
                TextField("例如 cmhk 或 ctm-mobile", text: $config.apnName)
                    .font(.subheadline.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            CSRowDivider(leading: 15)

            VStack(alignment: .leading, spacing: 8) {
                Text("IP 协议栈（本地与漫游）")
                    .font(.subheadline.weight(.medium))
                Picker("IP 协议", selection: $config.protocolMask) {
                    ForEach(CSAPNProtocolMask.allCases) { mask in
                        Text(mask.shortTitle).tag(mask)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            CSRowDivider(leading: 15)

            Toggle(isOn: $config.includeAttachAPN) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("同步写入 AttachAPN")
                        .font(.subheadline.weight(.medium))
                    Text("同时配置网络附着与数据漫游接入点，推荐开启")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.green)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)

            CSRowDivider(leading: 15)

            DisclosureGroup(isExpanded: $showAdvanced) {
                VStack(spacing: 10) {
                    HStack {
                        Text("用户名")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        TextField("留空（默认）", text: $config.username)
                            .font(.caption.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    Divider().opacity(0.35)
                    HStack {
                        Text("密码")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        SecureField("留空（默认）", text: $config.password)
                            .font(.caption.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    Divider().opacity(0.35)
                    HStack {
                        Text("认证方式")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("认证方式", selection: $config.authType) {
                            ForEach(CSAPNAuthType.allCases) { auth in
                                Text(auth.rawValue).tag(auth)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 140)
                    }
                    Divider().opacity(0.35)
                    Toggle(isOn: $config.enableXLAT464) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("启用 XLAT464")
                                .font(.caption.weight(.medium))
                            Text("仅纯 IPv6 漫游兼容 IPv4 应用时按需开启")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .controlSize(.small)
                    .tint(.blue)
                }
                .padding(.top, 8)
            } label: {
                Text("高级选项（用户名 / 认证 / XLAT464）")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
        }
    }

    // MARK: - 3. 双卡 iOS 限制提醒卡片

    private var dualSimWarningCard: some View {
        HStack(alignment: .top, spacing: 11) {
            CSIconBadge(systemName: "exclamationmark.triangle.fill", colors: [.orange, .yellow], size: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text("双卡 iOS 限制提醒")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text("Apple 的 com.apple.cellular 描述文件在双卡 iPhone 上无法单独指定卡1/卡2，而是作用于当前蜂窝数据连接；用完切回国内卡上网时如果不想受影响，在「设置 → 通用 → VPN 与设备管理」里一键移除描述文件即可立即还原。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .csGlassSurface(cornerRadius: 22, interactive: false, tint: Color.orange.opacity(0.13))
    }

    // MARK: - 4. 状态反馈条

    private func installHintBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .padding(.top, 2)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(13)
        .csGlassSurface(cornerRadius: 18, interactive: false, tint: Color.green.opacity(0.13))
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .padding(.top, 2)
            Text(text)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(13)
        .csGlassSurface(cornerRadius: 18, interactive: false, tint: Color.red.opacity(0.12))
    }

    // MARK: - 5. 一键安装与导出按钮

    private var actionsSection: some View {
        VStack(spacing: 10) {
            Button {
                installViaSafari()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "safari.fill")
                    Text("一键拉起 Safari 安装描述文件")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(config.preset.accent)
            .disabled(!config.isValid)

            Button {
                exportMobileConfigFile()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                    Text("导出 / 存到「文件」(.mobileconfig)")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
            }
            .buttonStyle(.bordered)
            .disabled(!config.isValid)
        }
        .padding(15)
        .csGlassSurface(cornerRadius: 24, interactive: false)
    }

    // MARK: - 6. XML 源码实时预览

    private var xmlPreviewSection: some View {
        CSSectionCard {
            DisclosureGroup(isExpanded: $showXMLPreview) {
                if let profile = previewProfile {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(profile.filename)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button(copiedXML ? "已复制" : "复制 XML") {
                                CSHaptic.light()
                                UIPasteboard.general.string = profile.xmlString
                                copiedXML = true
                            }
                            .font(.caption.weight(.semibold))
                        }
                        Text(profile.xmlString)
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 8)
                } else {
                    Text("请输入有效的 APN 名称以预览描述文件源码。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
            } label: {
                Label("预览 .mobileconfig 源码（本地生成，零联网）", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
        }
    }

    // MARK: - 执行动作

    private func installViaSafari() {
        errorText = nil
        installBannerText = nil
        do {
            let profile = try CSAPNProfileBuilder.build(config)
            let url = try CSLocalProfileHTTPServer.shared.serveProfile(profile)
            CSHaptic.success()
            UIApplication.shared.open(url, options: [:]) { opened in
                DispatchQueue.main.async {
                    if opened {
                        installBannerText = "已通过本机回环服务拉起 Safari 下载 \(profile.filename)。请在系统弹窗点「允许」，随后前往「设置 → 已下载描述文件」完成安装。"
                    } else {
                        CSLocalProfileHTTPServer.shared.stop()
                        errorText = "未能拉起 Safari，请改用下方「导出 .mobileconfig」保存到文件后安装。"
                    }
                }
            }
        } catch {
            CSHaptic.error()
            errorText = error.localizedDescription
        }
    }

    private func exportMobileConfigFile() {
        errorText = nil
        do {
            let profile = try CSAPNProfileBuilder.build(config)
            let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(profile.filename)
            try profile.data.write(to: tmp, options: .atomic)
            CSHaptic.light()
            exportURL = tmp
        } catch {
            CSHaptic.error()
            errorText = error.localizedDescription
        }
    }
}
