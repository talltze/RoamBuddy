//
//  CarrierSwitchModel.swift
//  CarrierSwitch —— 双卡符号链接切换、真实 PLMN 读取与备份管理状态机
//

import Foundation
import CoreTelephony
import Darwin
import SwiftUI
import UIKit

// MARK: - 内置运营商切换目标

enum CarrierTarget: String, CaseIterable, Identifiable {
    case cmhk
    case ctm
    case cmcc
    case unicom
    case telecom
    case cbn
    case nonPublic
    case custom

    var id: String { rawValue }

    /// 首页 C 系列基带首选四大国内运营商（2×2 网格）
    static var roamingProviderGridTargets: [CarrierTarget] {
        [.cmcc, .unicom, .telecom, .cbn]
    }

    /// 首页可选的漫游提供商全集（3×2 网格）
    static var roamingProviders: [CarrierTarget] {
        [.cmcc, .unicom, .telecom, .cbn, .nonPublic, .custom]
    }

    var candidatePaths: [String] {
        switch self {
        case .cmcc: return [CSCMCCBundlePath, CSCMCCNamedBundlePath]
        case .cmhk: return [CSCMHKBundlePath, CSCMHKNamedBundlePath]
        case .ctm: return [CSCTMBundlePath, CSCTMNamedBundlePath]
        case .unicom: return [CSUnicomBundlePath, CSUnicomNamedBundlePath]
        case .telecom: return [CSCTCNBundlePath, CSCTCNNamedBundlePath]
        case .cbn: return [CSCBNBundlePath, CSCBNNamedBundlePath]
        case .nonPublic: return [CSNonPublicBundlePath]
        case .custom: return []
        }
    }

    var title: String {
        switch self {
        case .cmcc: return "中国移动"
        case .cmhk: return "CMHK"
        case .ctm: return "CTM"
        case .unicom: return "中国联通"
        case .telecom: return "中国电信"
        case .cbn: return "中国广电"
        case .nonPublic: return "非公网络"
        case .custom: return "自定义配置"
        }
    }

    var shortName: String {
        switch self {
        case .cmcc: return "中国移动"
        case .cmhk: return "CMHK"
        case .ctm: return "CTM"
        case .unicom: return "中国联通"
        case .telecom: return "中国电信"
        case .cbn: return "中国广电"
        case .nonPublic: return "非公网络"
        case .custom: return "自定义配置"
        }
    }

    var code: String {
        switch self {
        case .cmcc: return "46000"
        case .cmhk: return "45412"
        case .ctm: return "45501"
        case .unicom: return "46001"
        case .telecom: return "46003"
        case .cbn: return "46015"
        case .nonPublic: return "315010"
        case .custom: return "手动输入"
        }
    }

    /// 执行切换预览行用（带 PLMN 代码，如 "中国移动 46000" / "中国联通 46001" / "非公网络 315010"）
    var previewLabel: String {
        "\(shortName) \(code)"
    }

    var subtitle: String {
        switch self {
        case .cmcc: return "CMHK / CTM 适用"
        case .cmhk: return "中国移动香港原厂配置"
        case .ctm: return "澳门电讯原厂配置"
        case .unicom: return "CTM 适用"
        case .telecom: return "内地电信标准配置"
        case .cbn: return "内地广电标准配置"
        case .nonPublic: return "通用 SA 漫游配置 · CMHK / CTM 通用"
        case .custom: return "手动输入目标代码或 Bundle 名称"
        }
    }

    var iconName: String {
        switch self {
        case .cmcc: return "antenna.radiowaves.left.and.right"
        case .cmhk: return "building.2.fill"
        case .ctm: return "globe.asia.australia.fill"
        case .unicom: return "dot.radiowaves.left.and.right"
        case .telecom: return "network"
        case .cbn: return "tv.and.mediabox"
        case .nonPublic: return "antenna.radiowaves.left.and.right"
        case .custom: return "slider.horizontal.3"
        }
    }

    var logoResourceName: String? {
        switch self {
        case .cmcc, .cmhk: return "CarrierLogoCMCC"
        case .unicom: return "CarrierLogoUnicom"
        case .telecom: return "CarrierLogoTelecom"
        case .cbn: return "CarrierLogoCBN"
        case .ctm: return "CarrierLogoCTM"
        default: return nil
        }
    }

    var accent: Color {
        switch self {
        case .cmcc: return Color(red: 0.14, green: 0.48, blue: 0.98)
        case .cmhk: return Color(red: 0.90, green: 0.25, blue: 0.44)
        case .ctm: return Color(red: 0.00, green: 0.56, blue: 0.78)
        case .unicom: return Color(red: 0.94, green: 0.32, blue: 0.22)
        case .telecom: return Color(red: 0.10, green: 0.42, blue: 0.86)
        case .cbn: return Color(red: 0.14, green: 0.68, blue: 0.58)
        case .nonPublic, .custom: return Color(red: 0.44, green: 0.34, blue: 0.96)
        }
    }
}

/// 用户通过「自定义方案」（手动输入）选定的目标运营商配置
struct CustomCarrierTarget: Codable, Equatable {
    let name: String
    let path: String
    let resolvedTarget: String?

    init(name: String, path: String, resolvedTarget: String?) {
        self.name = name
        self.path = path
        self.resolvedTarget = resolvedTarget
    }

    init(entry: CSCarrierBundleEntry) {
        self.name = entry.name
        self.path = entry.fullPath
        self.resolvedTarget = entry.resolvedTarget
    }

    var descriptor: CarrierDescriptor {
        CarrierDescriptor.describe(path)
    }

    /// 展示标题：优先识别常见中文/港澳名称，其次提取所指 Bundle 名称，兜底使用条目名
    var displayTitle: String {
        let desc = descriptor
        if desc.fullName != desc.code {
            return desc.fullName
        }
        if let resolved = resolvedTarget, !resolved.isEmpty {
            let clean = resolved.replacingOccurrences(of: ".bundle", with: "")
            if !clean.isEmpty { return clean }
        }
        let clean = name.replacingOccurrences(of: ".bundle", with: "")
        return clean.isEmpty ? name : clean
    }

    var previewLabel: String {
        if displayTitle == name { return name }
        return "\(displayTitle) \(name)"
    }
}

// MARK: - 卡槽与真实符号链接描述符

enum CarrierSlot: Int, CaseIterable, Identifiable {
    case one = 1
    case two = 2

    var id: Int { rawValue }
    var title: String { "卡\(rawValue)" }
    var simLabel: String { "SIM \(rawValue)" }
    var linkName: String {
        switch self {
        case .one: return CSCarrier1LinkName
        case .two: return CSCarrier2LinkName
        }
    }
}

/// 直接由 POSIX readlink() 返回的真实软链路径构造，绝不以预设枚举号段覆盖真实 PLMN。
struct CarrierDescriptor {
    /// 紧凑展示用（例如还原按钮上的 "46009" / "45501" / "NonPublic"）
    let shortName: String
    /// 运营商中文/标准名称（例如 "中国联通" / "CTM" / "NonPublic"）
    let fullName: String
    /// POSIX readlink() 真实末级组件（例如 "46009"、"46001"、"45501"、"NonPublicNetwork"）
    let code: String
    /// 底部切换预览用（例如 "中国联通 46009"、"CTM 45501"、"NonPublic"）
    let previewLabel: String
    let iconName: String
    let logoResourceName: String?

    static let unknown = CarrierDescriptor(
        shortName: "未知",
        fullName: "尚未识别",
        code: "未检测",
        previewLabel: "未知",
        iconName: "questionmark.circle",
        logoResourceName: nil
    )

    static func describe(_ target: String?) -> CarrierDescriptor {
        guard var trimmed = target, !trimmed.isEmpty else { return .unknown }
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        let rawComponent = (trimmed as NSString).lastPathComponent
        let isNumericPLMN = rawComponent.count >= 5 && rawComponent.allSatisfy(\.isNumber)

        switch rawComponent {
        case "46000", "46002", "46004", "46007", "46008", "CMCC_cn.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "CMCC",
                fullName: "中国移动",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "中国移动 \(rawComponent)" : "中国移动",
                iconName: CarrierTarget.cmcc.iconName,
                logoResourceName: "CarrierLogoCMCC"
            )
        case "46001", "46006", "46009", "Unicom_cn.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "联通",
                fullName: "中国联通",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "中国联通 \(rawComponent)" : "中国联通",
                iconName: CarrierTarget.unicom.iconName,
                logoResourceName: "CarrierLogoUnicom"
            )
        case "46003", "46005", "46011", "ChinaTelecom_cn.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "电信",
                fullName: "中国电信",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "中国电信 \(rawComponent)" : "中国电信",
                iconName: CarrierTarget.telecom.iconName,
                logoResourceName: "CarrierLogoTelecom"
            )
        case "46015", "CBN_cn.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "广电",
                fullName: "中国广电",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "中国广电 \(rawComponent)" : "中国广电",
                iconName: CarrierTarget.cbn.iconName,
                logoResourceName: "CarrierLogoCBN"
            )
        case "45403", "45404", "45405", "Hutchison_hk.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "3 HK",
                fullName: "3 HK",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "3 HK \(rawComponent)" : "3 HK",
                iconName: "antenna.radiowaves.left.and.right",
                logoResourceName: nil
            )
        case "45400", "45402", "45410", "45418", "CSL_hk.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "CSL",
                fullName: "CSL",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "CSL \(rawComponent)" : "CSL",
                iconName: "antenna.radiowaves.left.and.right",
                logoResourceName: nil
            )
        case "45406", "45415", "45417", "SmarTone_hk.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "SmarTone",
                fullName: "SmarTone",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "SmarTone \(rawComponent)" : "SmarTone",
                iconName: "antenna.radiowaves.left.and.right",
                logoResourceName: nil
            )
        case "45412", "45413", "CMCC_hk.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "CMHK",
                fullName: "CMHK",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "CMHK \(rawComponent)" : "CMHK",
                iconName: CarrierTarget.cmhk.iconName,
                logoResourceName: "CarrierLogoCMCC"
            )
        case "45501", "45504", "CTM_mo.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "CTM",
                fullName: "CTM",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "CTM \(rawComponent)" : "CTM",
                iconName: CarrierTarget.ctm.iconName,
                logoResourceName: "CarrierLogoCTM"
            )
        case "45502", "45507", "ChinaTelecom_mo.bundle", "CTMacau_mo.bundle":
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : "CTMO",
                fullName: "CTMO",
                code: rawComponent,
                previewLabel: isNumericPLMN ? "CTMO \(rawComponent)" : "CTMO",
                iconName: "antenna.radiowaves.left.and.right",
                logoResourceName: nil
            )
        case "315010":
            return CarrierDescriptor(
                shortName: "315010",
                fullName: "非公网络",
                code: "315010",
                previewLabel: "非公网络 315010",
                iconName: CarrierTarget.nonPublic.iconName,
                logoResourceName: nil
            )
        case "NonPublicNetwork.bundle":
            return CarrierDescriptor(
                shortName: "非公网络",
                fullName: "非公网络",
                code: "NonPublicNetwork",
                previewLabel: "非公网络",
                iconName: CarrierTarget.nonPublic.iconName,
                logoResourceName: nil
            )
        default:
            let clean = rawComponent.replacingOccurrences(of: ".bundle", with: "")
            let display = clean.isEmpty ? CSDisplayNameForTarget(trimmed) : clean
            return CarrierDescriptor(
                shortName: isNumericPLMN ? rawComponent : display,
                fullName: display,
                code: rawComponent,
                previewLabel: display,
                iconName: "link",
                logoResourceName: nil
            )
        }
    }

    var summaryLabel: String {
        if fullName == code { return fullName }
        return "\(fullName) · \(code)"
    }
}

struct BackupRecord: Codable, Equatable {
    let name: String
    let target: String
    let originalDirectoryMode: UInt32
    let createdAt: Date
    let slot: Int
}

struct ModelAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct OperationSummary: Identifiable {
    enum Kind: Equatable {
        case switched
        case restored
        case resetAll
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String
    let before: String?
    let after: String
    let backupName: String?
    let savedCurrentAs: String?
    let warnings: [String]
    let directoryModeAfter: String?
}

enum CSAccessRouteChoice: Int, CaseIterable, Identifiable {
    case auto = 0
    case preferHotdog = 1
    case worseQueryOnly = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动（worse_query → hotd0g）"
        case .preferHotdog: return "优先 hotd0g（iOS 27.3+ / 通用）"
        case .worseQueryOnly: return "仅 worse_query（App Group）"
        }
    }

    var shortTitle: String {
        switch self {
        case .auto: return "自动双通道"
        case .preferHotdog: return "hotd0g 优先"
        case .worseQueryOnly: return "仅 worse_query"
        }
    }
}

// MARK: - 主状态机

private enum DefaultsKey {
    static let backupRecords = "carrierswitch.glass.backupRecords.v2"
    static let selectedTarget = "carrierswitch.glass.selectedTarget.v1"
    static let customTarget = "carrierswitch.glass.customTarget.v1"
    static let selectedSlot = "carrierswitch.glass.selectedSlot.v1"
    static let lockAfterSwitch = "carrierswitch.glass.lockAfterSwitch.v1"
    static let lastMutationEpoch = "carrierswitch.glass.lastMutationEpoch.v1"
    static let accessRoute = "carrierswitch.glass.accessRoute.v1"
}

final class CarrierSwitchModel: ObservableObject {
    @Published private(set) var status: CSWorkspaceStatus?
    @Published private(set) var statusBySlot: [Int: CSWorkspaceStatus] = [:]
    @Published private(set) var isRefreshing = false
    @Published private(set) var isWorking = false
    @Published private(set) var backupRecords: [BackupRecord] = []
    @Published private(set) var selectedSlot: CarrierSlot = .one
    @Published private(set) var autoDetectedSlot: CarrierSlot?
    @Published private(set) var autoDetectionMessage = "正在识别蜂窝数据卡…"
    @Published private(set) var autoDetectionDetail = ""
    @Published var selectedTarget: CarrierTarget = .nonPublic
    @Published var customTarget: CustomCarrierTarget?
    @Published var lockAfterSwitch = true

    // 系统重启检测
    @Published private(set) var lastMutationEpoch: TimeInterval = 0
    @Published private(set) var currentBootEpoch: TimeInterval = 0

    // 沙盒通道设置
    @Published var accessRoute: CSAccessRouteChoice = .auto

    // 全局弹窗与面板
    @Published var alert: ModelAlert?
    @Published var operationSummary: OperationSummary?
    @Published var showFolderPicker = false

    private let defaults = UserDefaults.standard
    private let bundleLinksDirectory = CSCarrierBundleLinksPath
    private let telephonyInfo = CTTelephonyNetworkInfo()
    private var didStart = false
    private var slotWasManuallySelected = false
    private var writeGeneration = 0

    init() {
        if let customData = defaults.data(forKey: DefaultsKey.customTarget),
           let decodedCustom = try? JSONDecoder().decode(CustomCarrierTarget.self, from: customData) {
            customTarget = decodedCustom
        }
        if let savedTarget = defaults.string(forKey: DefaultsKey.selectedTarget),
           let target = CarrierTarget(rawValue: savedTarget),
           CarrierTarget.roamingProviders.contains(target) {
            selectedTarget = (target == .custom && customTarget == nil) ? .nonPublic : target
        }
        if let savedSlot = CarrierSlot(rawValue: defaults.integer(forKey: DefaultsKey.selectedSlot)) {
            selectedSlot = savedSlot
        }
        if defaults.object(forKey: DefaultsKey.lockAfterSwitch) != nil {
            lockAfterSwitch = defaults.bool(forKey: DefaultsKey.lockAfterSwitch)
        }
        if let data = defaults.data(forKey: DefaultsKey.backupRecords),
           let records = try? JSONDecoder().decode([BackupRecord].self, from: data) {
            backupRecords = records
        }
        lastMutationEpoch = defaults.double(forKey: DefaultsKey.lastMutationEpoch)
        currentBootEpoch = CSReadSystemBootTime()

        let rawRoute = defaults.object(forKey: DefaultsKey.accessRoute) != nil
            ? defaults.integer(forKey: DefaultsKey.accessRoute)
            : Int(wq_access_route().rawValue)
        let route = CSAccessRouteChoice(rawValue: rawRoute) ?? .auto
        accessRoute = route
        if let wqRoute = WQAccessRoute(rawValue: route.rawValue) {
            wq_set_access_route(wqRoute)
        }
    }

    // MARK: - 派生状态

    var currentDescriptor: CarrierDescriptor {
        CarrierDescriptor.describe(status?.linkTarget)
    }

    func descriptor(for slot: CarrierSlot) -> CarrierDescriptor {
        CarrierDescriptor.describe(statusBySlot[slot.rawValue]?.linkTarget)
    }

    /// 精确比对真实 readlink() 路径与目标候选项（如 46009 不会误判为 46001）。
    func isTargetActive(_ target: CarrierTarget, on slot: CarrierSlot) -> Bool {
        guard let current = statusBySlot[slot.rawValue]?.linkTarget else { return false }
        let normCurrent = normalizePath(current)
        if target == .custom {
            guard let custom = customTarget else { return false }
            return normalizePath(custom.path) == normCurrent
        }
        return target.candidatePaths.contains(where: { normalizePath($0) == normCurrent })
    }

    var selectedTargetPaths: [String] {
        if selectedTarget == .custom {
            return customTarget.map { [$0.path] } ?? []
        }
        return selectedTarget.candidatePaths
    }

    var selectedTargetTitle: String {
        if selectedTarget == .custom {
            return customTarget?.displayTitle ?? "自定义配置"
        }
        return selectedTarget.title
    }

    var selectedTargetCode: String {
        if selectedTarget == .custom {
            return customTarget?.name ?? "未选择"
        }
        return selectedTarget.code
    }

    var selectedTargetPreviewLabel: String {
        if selectedTarget == .custom {
            return customTarget?.previewLabel ?? "请选择自定义配置"
        }
        return selectedTarget.previewLabel
    }

    var isCurrentTargetSelected: Bool {
        isTargetActive(selectedTarget, on: selectedSlot)
    }

    func backups(for slot: CarrierSlot) -> [CSBackupItem] {
        statusBySlot[slot.rawValue]?.backups ?? []
    }

    var backups: [CSBackupItem] {
        status?.backups ?? []
    }

    func backupRecord(for slot: CarrierSlot) -> BackupRecord? {
        backupRecords.first(where: { $0.slot == slot.rawValue })
    }

    var backupRecord: BackupRecord? {
        backupRecord(for: selectedSlot)
    }

    var activeBackup: CSBackupItem? {
        guard let record = backupRecord else { return backups.first }
        return backups.first(where: { $0.name == record.name }) ?? backups.first
    }

    var isDirectoryLocked: Bool {
        guard let status, status.directoryReadable else { return false }
        return status.directoryMode & 0o222 == 0
    }

    /// 底层引擎在目录已锁定时会自动临时解锁、切换并重新锁定 0555。
    var canSwitch: Bool {
        guard let status else { return false }
        return status.accessReady
            && status.linkKind == .symbolicLink
            && !selectedTargetPaths.isEmpty
            && !isCurrentTargetSelected
            && !isWorking
    }

    var switchButtonTitle: String {
        if isWorking { return "正在切换…" }
        if let status, !status.accessReady { return "需要先完成权限授权" }
        if status?.linkKind != .symbolicLink { return "\(selectedSlot.title) 链接不可用" }
        if selectedTarget == .custom && customTarget == nil { return "请选择自定义配置" }
        if isCurrentTargetSelected { return "\(selectedSlot.title) 当前已是此配置" }
        return "切换 \(selectedSlot.title) → \(selectedTargetTitle)"
    }

    var needsRebootReminder: Bool {
        lastMutationEpoch > 0 && currentBootEpoch > 0 && lastMutationEpoch > currentBootEpoch
    }

    var rebootStatusText: String {
        guard lastMutationEpoch > 0 else { return "暂无修改记录" }
        if needsRebootReminder {
            return "有待生效的配置更改，重启 iPhone 后生效"
        }
        return "设备已重启，上次配置已加载"
    }

    var accessRouteBadgeText: String {
        guard let status else { return "检测通道…" }
        if !status.accessReady { return "通道待授权" }
        return status.worseQueryAvailable ? "双通道就绪" : "hotd0g 就绪"
    }

    var accessRouteSummary: String {
        guard let status else { return "访问通道检测中" }
        if status.worseQueryAvailable {
            return status.accessReady ? "双通道就绪（worse_query / hotd0g）" : "worse_query 可用 · 等待权限就绪"
        }
        return status.accessReady ? "hotd0g 通道就绪" : "hotd0g 通道 · 待授权"
    }

    private func normalizePath(_ p: String) -> String {
        var s = p
        if s == "/var" || s.hasPrefix("/var/") { s = "/private" + s }
        while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
        return s
    }

    // MARK: - 生命周期与刷新

    func start() {
        if didStart { return }
        didStart = true
        refresh()
    }

    func refresh() {
        if isRefreshing || isWorking { return }
        isRefreshing = true
        currentBootEpoch = CSReadSystemBootTime()
        let linksDir = bundleLinksDirectory
        let generation = writeGeneration

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let first = CSInspectWorkspace(linksDir, CSCarrier1LinkName)
            let second = CSInspectWorkspace(linksDir, CSCarrier2LinkName)
            let telephony = CSDetectActiveDataSlot()

            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefreshing = false
                guard generation == self.writeGeneration else {
                    self.refresh()
                    return
                }
                self.adopt([1: first, 2: second])
                self.applyTelephonyDetection(telephony)
                self.persistDiagnostics()
            }
        }
    }

    private func adopt(_ nextStatuses: [Int: CSWorkspaceStatus]) {
        statusBySlot = nextStatuses
        status = nextStatuses[selectedSlot.rawValue] ?? nextStatuses[1] ?? nextStatuses[2]

        let survivors = backupRecords.filter { record in
            guard let slotStatus = nextStatuses[record.slot], slotStatus.accessReady else { return true }
            return slotStatus.backups.contains(where: { $0.name == record.name })
        }
        if survivors.count != backupRecords.count {
            backupRecords = survivors
            saveBackupRecords()
        }
    }

    private func applyStatus(_ newStatus: CSWorkspaceStatus?, slot: CarrierSlot) {
        if let newStatus { statusBySlot[slot.rawValue] = newStatus }
        if selectedSlot == slot { status = newStatus }
    }

    private func markMutationTimestamp() {
        let now = Date().timeIntervalSince1970
        lastMutationEpoch = now
        currentBootEpoch = CSReadSystemBootTime()
        defaults.set(now, forKey: DefaultsKey.lastMutationEpoch)
    }

    // MARK: - 沙盒通道与文件夹选择

    func presentFolderPicker() {
        showFolderPicker = true
    }

    func setAccessRoute(_ route: CSAccessRouteChoice) {
        accessRoute = route
        defaults.set(route.rawValue, forKey: DefaultsKey.accessRoute)
        if let wqRoute = WQAccessRoute(rawValue: route.rawValue) {
            wq_set_access_route(wqRoute)
        }
        wq_hotdog_reset()
        refresh()
    }

    func resetAccessCache() {
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var errNS: NSString?
            let ok = wq_reset_access_cache(&errNS)
            wq_hotdog_reset()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                if ok {
                    CSHaptic.success()
                    self.alert = ModelAlert(title: "访问缓存已重置", message: "App Group 缓存与 hotd0g 会话已重置，正在重新检测通道。")
                } else {
                    CSHaptic.warning()
                    self.alert = ModelAlert(title: "缓存重置提示", message: (errNS as String?) ?? "当前未检测到需要修复的 App Group 缓存，已重置 hotd0g 连接。")
                }
                self.refresh()
            }
        }
    }

    func setCarrierFolder(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        let accepted = wq_hotdog_set_carrier_url(url)
        if accessed { url.stopAccessingSecurityScopedResource() }
        if accepted {
            CSHaptic.success()
            wq_hotdog_reset()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refresh()
            }
        } else {
            CSHaptic.error()
            alert = ModelAlert(
                title: "无法使用这个文件夹",
                message: "请进入「我的 iPhone」下的普通文件夹后点右上角蓝色「打开」作为 hotd0g FileProvider 中转标记。"
            )
        }
    }

    // MARK: - 自动识别当前蜂窝数据卡

    private func applyTelephonyDetection(_ result: [String: Any]) {
        let slotNumber = (result["slot"] as? NSNumber)?.intValue ?? 0
        let source = result["source"] as? String ?? ""
        let detail = result["detail"] as? String ?? ""
        autoDetectionDetail = detail.isEmpty ? source : "\(source): \(detail)"

        if let slot = CarrierSlot(rawValue: slotNumber) {
            let desc = descriptor(for: slot)
            autoDetectedSlot = slot
            autoDetectionMessage = "蜂窝数据卡：\(slot.title) · \(desc.previewLabel)"
            if !slotWasManuallySelected && !isWorking && slot != selectedSlot {
                setSelectedSlot(slot)
            }
            return
        }
        autoDetectedSlot = nil
        autoDetectionMessage = "请点选上方卡槽"
    }

    // MARK: - 卡槽、目标与目录锁控制

    private func setSelectedSlot(_ slot: CarrierSlot) {
        selectedSlot = slot
        status = statusBySlot[slot.rawValue]
        defaults.set(slot.rawValue, forKey: DefaultsKey.selectedSlot)
    }

    func selectSlot(_ slot: CarrierSlot) {
        guard !isWorking else { return }
        slotWasManuallySelected = true
        guard slot != selectedSlot else { return }
        setSelectedSlot(slot)
    }

    func selectTarget(_ target: CarrierTarget) {
        selectedTarget = target
        defaults.set(target.rawValue, forKey: DefaultsKey.selectedTarget)
    }

    func selectCustomTarget(_ target: CustomCarrierTarget) {
        customTarget = target
        if let data = try? JSONEncoder().encode(target) {
            defaults.set(data, forKey: DefaultsKey.customTarget)
        }
        selectTarget(.custom)
    }

    func setLockAfterSwitch(_ value: Bool) {
        lockAfterSwitch = value
        defaults.set(value, forKey: DefaultsKey.lockAfterSwitch)
    }

    func setBundleLinksLocked(_ locked: Bool) {
        guard !isWorking, !isRefreshing, let status, status.accessReady else { return }
        guard isDirectoryLocked != locked else { return }
        let slot = selectedSlot
        let linksDir = bundleLinksDirectory
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSSetBundleLinksLocked(linksDir, locked, slot.linkName)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                if let nextStatus = result.status {
                    self.applyStatus(nextStatus, slot: slot)
                }
                if result.ok {
                    CSHaptic.light()
                } else {
                    CSHaptic.error()
                    self.alert = ModelAlert(title: locked ? "锁定失败" : "解锁失败", message: result.message)
                }
                self.refresh()
            }
        }
    }

    // MARK: - 切换运营商链接

    func performSwitch() {
        guard canSwitch else { return }
        let candidatePaths = selectedTargetPaths
        guard !candidatePaths.isEmpty else { return }
        let slot = selectedSlot
        let backup = nextBackupName(slot: slot)
        let lock = lockAfterSwitch
        let linksDir = bundleLinksDirectory
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSSwitchLinkToCandidates(linksDir, slot.linkName, candidatePaths, backup, lock)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                if result.ok {
                    CSHaptic.success()
                    self.markMutationTimestamp()
                    if let backupName = result.backupName, let previousTarget = result.previousTarget {
                        self.replaceBackupRecord(BackupRecord(
                            name: backupName,
                            target: previousTarget,
                            originalDirectoryMode: result.directoryModeBefore,
                            createdAt: Date(),
                            slot: slot.rawValue
                        ))
                    }
                    self.operationSummary = self.summary(from: result, kind: .switched, slot: slot)
                } else {
                    CSHaptic.error()
                    self.alert = ModelAlert(title: "切换失败", message: self.failureMessage(from: result))
                }
                self.refresh()
            }
        }
    }

    /// 无备份时从「备份恢复」页手动切回原厂运营商配置（原子替换并自动备份当前链接）
    func restoreToStockTarget(_ target: CarrierTarget, slot: CarrierSlot) {
        guard !isWorking,
              let slotStatus = statusBySlot[slot.rawValue],
              slotStatus.accessReady,
              slotStatus.linkKind == .symbolicLink else { return }
        let backup = nextBackupName(slot: slot)
        let linksDir = bundleLinksDirectory
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSSwitchLinkToCandidates(linksDir, slot.linkName, target.candidatePaths, backup, false)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                if result.ok {
                    CSHaptic.success()
                    self.markMutationTimestamp()
                    if let backupName = result.backupName, let previousTarget = result.previousTarget {
                        self.replaceBackupRecord(BackupRecord(
                            name: backupName,
                            target: previousTarget,
                            originalDirectoryMode: result.directoryModeBefore,
                            createdAt: Date(),
                            slot: slot.rawValue
                        ))
                    }
                    self.operationSummary = self.summary(from: result, kind: .restored, slot: slot)
                } else {
                    CSHaptic.error()
                    self.alert = ModelAlert(title: "恢复原厂配置失败", message: self.failureMessage(from: result))
                }
                self.refresh()
            }
        }
    }

    /// 还原所有运营商配置：清空 BundleLinks、Library/Preferences、Overlay 三个目录内的全部文件（保留三个目录本身），清空后提示重启。
    func resetAllCarrierConfigs() {
        guard !isWorking else { return }
        let slot = selectedSlot
        let linksDir = bundleLinksDirectory
        let targetDirs = [
            CSCarrierBundleLinksPath,
            CSCarrierPreferencesPath,
            CSCarrierOverlayPath
        ]
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSResetCarrierDirectories(targetDirs, linksDir, slot.linkName)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                if let nextStatus = result.status {
                    self.applyStatus(nextStatus, slot: slot)
                }
                if result.ok {
                    CSHaptic.success()
                    self.markMutationTimestamp()
                    if !self.backupRecords.isEmpty {
                        self.backupRecords = []
                        self.saveBackupRecords()
                    }
                    self.operationSummary = OperationSummary(
                        kind: .resetAll,
                        title: "已还原所有配置",
                        message: "已清空 3 个运营商目录内的全部文件（目录本身完整保留），请立即重启 iPhone 让系统重建原厂运营商配置。",
                        before: nil,
                        after: "共清空 \(result.itemsRemoved) 项（\(result.directoriesProcessed) 个目录已保留）",
                        backupName: result.clearedDirectories.joined(separator: "\n"),
                        savedCurrentAs: nil,
                        warnings: result.warnings,
                        directoryModeAfter: result.status?.directoryModeString
                    )
                } else {
                    CSHaptic.error()
                    let detail = result.warnings.isEmpty
                        ? result.message
                        : "\(result.message)\n\n" + result.warnings.joined(separator: "\n")
                    self.alert = ModelAlert(title: "还原所有配置未完成", message: detail)
                }
                self.refresh()
            }
        }
    }

    // MARK: - 备份恢复与删除

    func oldAutomaticBackups(for slot: CarrierSlot) -> [CSBackupItem] {
        let list = backups(for: slot)
        let autoList = list.filter { $0.automatic }
        let recorded = backupRecord(for: slot)?.name
        guard let newest = autoList.first(where: { $0.name == recorded }) ?? autoList.first else { return [] }
        return list.filter { $0.automatic && $0.name != newest.name }
    }

    func restoreBackup(named name: String, slot: CarrierSlot) {
        guard let item = backups(for: slot).first(where: { $0.name == name }), !isWorking else { return }
        let record = backupRecord(for: slot)
        let mode = record?.name == name ? record?.originalDirectoryMode ?? 0o755 : 0o755
        let linksDir = bundleLinksDirectory
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSRestoreBackup(linksDir, slot.linkName, item.name, mode)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                if result.ok {
                    CSHaptic.success()
                    self.markMutationTimestamp()
                    if let savedName = result.savedCurrentAs, let previousTarget = result.previousTarget {
                        self.replaceBackupRecord(BackupRecord(
                            name: savedName,
                            target: previousTarget,
                            originalDirectoryMode: result.directoryModeAfter,
                            createdAt: Date(),
                            slot: slot.rawValue
                        ))
                    }
                    self.operationSummary = self.summary(from: result, kind: .restored, slot: slot)
                } else {
                    CSHaptic.error()
                    self.alert = ModelAlert(title: "恢复失败", message: self.failureMessage(from: result))
                }
                self.refresh()
            }
        }
    }

    func deleteBackups(named names: [String], slot: CarrierSlot, completion: @escaping (ModelAlert?) -> Void) {
        guard !names.isEmpty, !isWorking else { return }
        let linksDir = bundleLinksDirectory
        isWorking = true
        writeGeneration += 1

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = CSDeleteBackups(linksDir, slot.linkName, names)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isWorking = false
                self.applyStatus(result.status, slot: slot)
                self.refresh()
                if !result.ok {
                    CSHaptic.error()
                    completion(ModelAlert(title: "删除失败", message: self.failureMessage(from: result)))
                } else if !result.warnings.isEmpty {
                    CSHaptic.warning()
                    completion(ModelAlert(title: result.message, message: result.warnings.joined(separator: "\n")))
                } else {
                    CSHaptic.success()
                    completion(nil)
                }
            }
        }
    }

    // MARK: - 诊断与辅助

    var diagnosticsText: String {
        var lines: [String] = []
        lines.append("漫游助手 (RoamBuddy) 诊断报告")
        lines.append("App: v\(CSBrand.version) (Build \(CSBrand.build)) · \(CSBrand.bundleID)")
        lines.append("iOS: \(UIDevice.current.systemVersion)")
        lines.append("Route Preference: \(accessRoute.title)")
        lines.append("Boot Epoch: \(Int(currentBootEpoch)) · Last Mutation: \(Int(lastMutationEpoch))")
        lines.append("")
        lines.append("BundleLinks: \(CSCarrierBundleLinksPath)")
        lines.append("Selected Slot: \(selectedSlot.title) · \(selectedSlot.linkName)")
        lines.append("AutoDetection: \(autoDetectionMessage) [\(autoDetectionDetail)]")
        lines.append("dataServiceIdentifier: \(telephonyInfo.dataServiceIdentifier ?? "—")")
        for slot in CarrierSlot.allCases {
            if let st = statusBySlot[slot.rawValue] {
                lines.append("SIM \(slot.rawValue) (\(slot.linkName)): kind=\(st.linkKind.rawValue) target=\(st.linkTarget ?? "—") exists=\(st.linkTargetExists) backups=\(st.backups.count)")
            }
        }
        if let status {
            lines.append("accessReady: \(status.accessReady)")
            lines.append("directoryMode: \(status.directoryModeString)")
            lines.append("worseQueryAvailable: \(status.worseQueryAvailable)")
            lines.append("appGroup: \(status.appGroupIdentifier ?? "—")")
            lines.append("hotdogStatus: \(status.hotdogStatus)")
            lines.append("hotdogCarrierState: \(status.hotdogCarrierState)")
            if let error = status.accessError { lines.append("accessError: \(error)") }
        }
        lines.append("")
        lines.append("— WQAccess Log (tail) —")
        let log = wq_log_text()
        lines.append(log.isEmpty ? "(empty)" : String(log.suffix(12000)))
        return lines.joined(separator: "\n")
    }

    private func persistDiagnostics() {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? diagnosticsText.write(to: documents.appendingPathComponent("RoamBuddyDiagnostics.txt"),
                                   atomically: true, encoding: .utf8)
    }

    private func nextBackupName(slot: CarrierSlot) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = String(UUID().uuidString.prefix(6))
        return "\(slot.linkName).carrierswitch-\(formatter.string(from: Date()))-\(suffix).bak"
    }

    private func replaceBackupRecord(_ record: BackupRecord) {
        backupRecords.removeAll(where: { $0.slot == record.slot })
        backupRecords.append(record)
        saveBackupRecords()
    }

    private func saveBackupRecords() {
        if let data = try? JSONEncoder().encode(backupRecords) {
            defaults.set(data, forKey: DefaultsKey.backupRecords)
        }
    }

    private func failureMessage(from result: CSOperationResult) -> String {
        var parts: [String] = [result.message]
        if result.rollbackAttempted {
            parts.append(result.rollbackSucceeded ? "已自动回滚，原链接保持完好。" : "自动回滚未完全成功，请检查当前状态。")
        }
        if !result.warnings.isEmpty {
            parts.append(result.warnings.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    private func summary(from result: CSOperationResult,
                         kind: OperationSummary.Kind,
                         slot: CarrierSlot) -> OperationSummary {
        let before = CarrierDescriptor.describe(result.previousTarget)
        let after = CarrierDescriptor.describe(result.resultingTarget)
        let title: String
        let message: String
        switch kind {
        case .switched:
            title = "切换完成"
            message = "\(slot.title) 的 \(slot.linkName) 已指向 \(after.summaryLabel)。请重启 iPhone 使新配置生效。"
        case .restored:
            title = "已恢复备份"
            message = "\(slot.title) 的 \(slot.linkName) 已恢复为 \(after.summaryLabel)。请重启 iPhone 生效。"
        case .resetAll:
            title = "已还原所有配置"
            message = "已清空 3 个运营商目录内的全部文件，请立即重启 iPhone 重建原厂配置。"
        }
        return OperationSummary(
            kind: kind,
            title: title,
            message: message,
            before: before.summaryLabel,
            after: after.summaryLabel,
            backupName: result.backupName,
            savedCurrentAs: result.savedCurrentAs,
            warnings: result.warnings,
            directoryModeAfter: String(format: "%04o", result.directoryModeAfter)
        )
    }
}
