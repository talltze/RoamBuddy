//
//  UpdateChecker.swift
//  RoamBuddy（漫游助手）—— GitHub Releases 自动/手动检查更新与更新弹窗（参考 GlassKing）
//

import SwiftUI
import UIKit

struct CSReleaseInfo: Identifiable, Equatable {
    let tagName: String
    let version: String
    let title: String
    let notes: String
    let htmlURL: URL
    let ipaURL: URL?
    let ipaSize: Int64?
    let publishedDateText: String?

    var id: String { tagName }

    var formattedSize: String? {
        guard let ipaSize, ipaSize > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: ipaSize, countStyle: .file)
    }
}

enum CSUpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(current: String, latest: String)
    case available(CSReleaseInfo)
    case failed(String)
}

@MainActor
final class CSUpdateChecker: ObservableObject {
    static let autoCheckKey = "RBAutoCheckUpdates"
    static let ignoredTagKey = "RBIgnoredReleaseTag"

    @Published private(set) var status: CSUpdateStatus = .idle
    @Published var presentedRelease: CSReleaseInfo? = nil
    @Published private(set) var dismissedBannerTag: String

    private var hasAutoChecked = false

    init() {
        UserDefaults.standard.register(defaults: [Self.autoCheckKey: true])
        self.dismissedBannerTag = UserDefaults.standard.string(forKey: Self.ignoredTagKey) ?? ""
    }

    var isChecking: Bool {
        if case .checking = status { return true }
        return false
    }

    var availableRelease: CSReleaseInfo? {
        if case .available(let info) = status { return info }
        return nil
    }

    var homeBannerRelease: CSReleaseInfo? {
        guard let info = availableRelease else { return nil }
        return info.tagName == dismissedBannerTag ? nil : info
    }

    func checkOnLaunchIfNeeded() async {
        guard !hasAutoChecked else { return }
        hasAutoChecked = true
        guard UserDefaults.standard.bool(forKey: Self.autoCheckKey) else { return }
        await checkNow(silent: true)
    }

    func checkNow(silent: Bool = false) async {
        guard !isChecking else { return }
        if !silent {
            status = .checking
        }

        var req = URLRequest(url: CSBrand.latestReleaseAPIURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("RoamBuddy/\(CSBrand.version)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                if !silent {
                    status = .failed("无法解析服务器响应，请稍后重试。")
                    CSHaptic.warning()
                }
                return
            }

            if http.statusCode == 404 {
                status = .upToDate(current: CSBrand.version, latest: "v\(CSBrand.version)")
                if !silent { CSHaptic.light() }
                return
            }

            if http.statusCode == 403 {
                if !silent {
                    status = .failed("GitHub 接口暂时限流，可直接前往 Releases 页面查看。")
                    CSHaptic.warning()
                }
                return
            }

            guard (200..<300).contains(http.statusCode) else {
                if !silent {
                    status = .failed("服务器返回 HTTP \(http.statusCode)，请稍后重试。")
                    CSHaptic.warning()
                }
                return
            }

            let dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            let remoteVersion = Self.normalizeVersion(dto.tagName)
            let htmlURL = URL(string: dto.htmlURL) ?? CSBrand.releasesURL
            let ipaAsset = dto.assets?.first(where: { $0.name == "RoamBuddy.ipa" })
                ?? dto.assets?.first(where: { $0.name.lowercased().hasSuffix(".ipa") })
            let ipaURL = ipaAsset.flatMap { URL(string: $0.browserDownloadURL) }
            let dateText = Self.formatISO8601Date(dto.publishedAt)

            let info = CSReleaseInfo(
                tagName: dto.tagName,
                version: remoteVersion,
                title: (dto.name?.isEmpty == false ? dto.name! : "\(CSBrand.name) \(dto.tagName)"),
                notes: (dto.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                htmlURL: htmlURL,
                ipaURL: ipaURL,
                ipaSize: ipaAsset?.size,
                publishedDateText: dateText
            )

            if Self.isNewerVersion(remoteVersion, than: CSBrand.version) {
                status = .available(info)
                if !silent {
                    if dismissedBannerTag == info.tagName {
                        dismissedBannerTag = ""
                        UserDefaults.standard.removeObject(forKey: Self.ignoredTagKey)
                    }
                    presentedRelease = info
                    CSHaptic.success()
                }
            } else {
                status = .upToDate(current: CSBrand.version, latest: dto.tagName)
                if !silent { CSHaptic.light() }
            }
        } catch {
            if !silent {
                status = .failed("网络检查失败：\(error.localizedDescription)")
                CSHaptic.warning()
            }
        }
    }

    func dismissBanner(for tagName: String) {
        dismissedBannerTag = tagName
        UserDefaults.standard.set(tagName, forKey: Self.ignoredTagKey)
    }

    static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        return s
    }

    static func isNewerVersion(_ remote: String, than local: String) -> Bool {
        let rParts = numericParts(remote)
        let lParts = numericParts(local)
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }

    private static func numericParts(_ version: String) -> [Int] {
        let core = normalizeVersion(version)
            .split(whereSeparator: { $0 == "-" || $0 == "+" })
            .first
            .map(String.init) ?? ""
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }

    private static func formatISO8601Date(_ raw: String?) -> String? {
        guard let raw, raw.count >= 10 else { return nil }
        return String(raw.prefix(10))
    }
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let publishedAt: String?
    let assets: [GitHubAssetDTO]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case assets
    }
}

private struct GitHubAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: String
    let size: Int64?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }
}

// MARK: - 发现新版本弹窗

struct CSUpdateSheetView: View {
    let release: CSReleaseInfo
    @EnvironmentObject private var updater: CSUpdateChecker
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ZStack {
                CSAuroraCanvas()

                ScrollView {
                    VStack(spacing: 18) {
                        VStack(spacing: 12) {
                            CSAppLogoMark(size: 68)
                            Text("发现新版本 \(release.tagName)")
                                .font(.title2.bold())
                            HStack(spacing: 8) {
                                Text("v\(CSBrand.version) → \(release.tagName)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.blue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.blue.opacity(0.14), in: Capsule())

                                if let size = release.formattedSize {
                                    Text(size)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                }

                                if let date = release.publishedDateText {
                                    Text(date)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .csGlassSurface(cornerRadius: 26, interactive: false)

                        VStack(alignment: .leading, spacing: 10) {
                            Label("更新说明", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                            Divider().opacity(0.4)
                            Text(release.notes.isEmpty ? "包含最新功能优化与问题修复，建议升级到最新版。" : release.notes)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(18)
                        .csGlassSurface(cornerRadius: 24, interactive: false)

                        VStack(spacing: 10) {
                            if let ipaURL = release.ipaURL {
                                Button {
                                    CSHaptic.success()
                                    openURL(ipaURL)
                                } label: {
                                    Label("下载最新 RoamBuddy.ipa", systemImage: "arrow.down.circle.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.glassProminent)
                            }

                            Button {
                                CSHaptic.light()
                                openURL(release.htmlURL)
                            } label: {
                                Label("前往 GitHub Release 页面", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.glass)

                            Button {
                                CSHaptic.soft()
                                updater.dismissBanner(for: release.tagName)
                                dismiss()
                            } label: {
                                Text("暂不提醒此版本")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
            }
            .navigationTitle("软件更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
