//
//  APNProfileBuilder.swift
//  RoamBuddy（漫游助手）—— 纯 Foundation Apple com.apple.cellular (.mobileconfig) 本地生成器
//

import Foundation

public enum CSAPNPreset: String, CaseIterable, Identifiable, Equatable {
    case cmhk
    case ctmPostpaid
    case ctmPrepaid
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cmhk: return "CMHK"
        case .ctmPostpaid: return "CTM 月费 / Chill"
        case .ctmPrepaid: return "CTM 预付卡"
        case .custom: return "自定义 APN"
        }
    }

    public var shortLabel: String {
        switch self {
        case .cmhk: return "CMHK"
        case .ctmPostpaid: return "CTM"
        case .ctmPrepaid: return "CTM 预付"
        case .custom: return "自定义"
        }
    }

    public var subtitle: String {
        switch self {
        case .cmhk: return "中国移动香港 · 上台 / MySIM / 储值卡"
        case .ctmPostpaid: return "澳门电讯 · 月费上台 / Chill 5G 卡"
        case .ctmPrepaid: return "澳门电讯 · 传统预付卡 / 游客卡"
        case .custom: return "手填任意 APN（如 mobile / cmnet 等）"
        }
    }

    public var defaultAPN: String {
        switch self {
        case .cmhk: return "cmhk"
        case .ctmPostpaid: return "ctm-mobile"
        case .ctmPrepaid: return "ctmprepaid"
        case .custom: return ""
        }
    }

    public var filenameTag: String {
        switch self {
        case .cmhk: return "CMHK"
        case .ctmPostpaid: return "CTM"
        case .ctmPrepaid: return "CTM-Prepaid"
        case .custom: return "Custom"
        }
    }
}

public enum CSAPNProtocolMask: Int, CaseIterable, Identifiable, Equatable {
    case dual = 3
    case ipv4 = 1
    case ipv6 = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .dual: return "IPv4 / IPv6 双栈"
        case .ipv4: return "仅 IPv4"
        case .ipv6: return "仅 IPv6"
        }
    }

    public var shortTitle: String {
        switch self {
        case .dual: return "IPv4/IPv6"
        case .ipv4: return "IPv4"
        case .ipv6: return "IPv6"
        }
    }
}

public enum CSAPNAuthType: String, CaseIterable, Identifiable, Equatable {
    case pap = "PAP"
    case chap = "CHAP"

    public var id: String { rawValue }
}

public struct CSAPNProfileConfig: Equatable {
    public var preset: CSAPNPreset
    public var apnName: String
    public var username: String
    public var password: String
    public var authType: CSAPNAuthType
    public var protocolMask: CSAPNProtocolMask
    public var includeAttachAPN: Bool
    public var enableXLAT464: Bool

    public init(
        preset: CSAPNPreset = .cmhk,
        apnName: String? = nil,
        username: String = "",
        password: String = "",
        authType: CSAPNAuthType = .pap,
        protocolMask: CSAPNProtocolMask = .dual,
        includeAttachAPN: Bool = true,
        enableXLAT464: Bool = false
    ) {
        self.preset = preset
        self.apnName = apnName ?? preset.defaultAPN
        self.username = username
        self.password = password
        self.authType = authType
        self.protocolMask = protocolMask
        self.includeAttachAPN = includeAttachAPN
        self.enableXLAT464 = enableXLAT464
    }

    public var trimmedAPN: String {
        apnName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isValid: Bool {
        let apn = trimmedAPN
        guard !apn.isEmpty, apn.count <= 100 else { return false }
        let disallowed = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        return apn.rangeOfCharacter(from: disallowed) == nil
    }
}

public struct CSGeneratedAPNProfile {
    public let data: Data
    public let xmlString: String
    public let filename: String
    public let displayName: String
}

public enum CSAPNProfileError: LocalizedError {
    case invalidAPNName
    case serializationFailed

    public var errorDescription: String? {
        switch self {
        case .invalidAPNName:
            return "请输入有效的 APN 名称（不能为空，且不能包含空格或换行）。"
        case .serializationFailed:
            return "无法序列化 .mobileconfig XML 描述文件。"
        }
    }
}

public enum CSAPNProfileBuilder {
    /// 固定标识符：iOS 全机仅允许安装 1 份 com.apple.cellular 载荷，
    /// 固定 PayloadIdentifier 可在切换 CMHK / CTM 时自动原地替换旧版，避免安装冲突。
    public static let rootPayloadIdentifier = "com.talltze.roambuddy.apn.profile"
    public static let cellularPayloadIdentifier = "com.talltze.roambuddy.apn.cellular"

    public static func build(_ config: CSAPNProfileConfig) throws -> CSGeneratedAPNProfile {
        guard config.isValid else {
            throw CSAPNProfileError.invalidAPNName
        }

        let apn = config.trimmedAPN
        let user = config.trimmedUsername
        let mask = config.protocolMask.rawValue

        var apnItem: [String: Any] = [
            "Name": apn,
            "AuthenticationType": config.authType.rawValue,
            "AllowedProtocolMask": mask,
            "AllowedProtocolMaskInRoaming": mask,
            "AllowedProtocolMaskInDomesticRoaming": mask,
            "DefaultProtocolMask": mask
        ]
        if config.enableXLAT464 {
            apnItem["EnableXLAT464"] = true
        }
        if !user.isEmpty {
            apnItem["Username"] = user
        }
        if !config.password.isEmpty {
            apnItem["Password"] = config.password
        }

        var cellularPayload: [String: Any] = [
            "PayloadType": "com.apple.cellular",
            "PayloadVersion": 1,
            "PayloadIdentifier": cellularPayloadIdentifier,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "蜂窝网络 APN（\(apn)）",
            "PayloadDescription": "配置蜂窝数据接入点 APN：\(apn)（\(config.protocolMask.title)）",
            "APNs": [apnItem]
        ]

        if config.includeAttachAPN {
            var attachAPN: [String: Any] = [
                "Name": apn,
                "AuthenticationType": config.authType.rawValue,
                "AllowedProtocolMask": mask
            ]
            if !user.isEmpty {
                attachAPN["Username"] = user
            }
            if !config.password.isEmpty {
                attachAPN["Password"] = config.password
            }
            cellularPayload["AttachAPN"] = attachAPN
        }

        let displayName = "漫游助手 · \(config.preset.shortLabel) APN (\(apn))"
        let description = "配置 \(config.preset.title) 蜂窝 APN（\(apn)），协议：\(config.protocolMask.title)。在双卡 iPhone 上作用于当前蜂窝数据连接；切回国内卡如需恢复，可在「设置 → 通用 → VPN 与设备管理」中一键移除。"

        let rootProfile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": rootPayloadIdentifier,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": displayName,
            "PayloadOrganization": "漫游助手 (RoamBuddy)",
            "PayloadDescription": description,
            "PayloadRemovalDisallowed": false,
            "PayloadContent": [cellularPayload]
        ]

        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: rootProfile, format: .xml, options: 0)
        } catch {
            throw CSAPNProfileError.serializationFailed
        }

        guard let xml = String(data: data, encoding: .utf8) else {
            throw CSAPNProfileError.serializationFailed
        }

        let safeAPN = sanitizeFilenameComponent(apn)
        let filename = "RoamBuddy-\(config.preset.filenameTag)-\(safeAPN).mobileconfig"
        return CSGeneratedAPNProfile(
            data: data,
            xmlString: xml,
            filename: filename,
            displayName: displayName
        )
    }

    public static func sanitizeFilenameComponent(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let cleaned = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        return cleaned.isEmpty ? "apn" : String(cleaned.prefix(40))
    }
}
