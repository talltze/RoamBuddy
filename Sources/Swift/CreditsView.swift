//
//  CreditsView.swift
//  CarrierSwitch —— 上游项目署名与 GNU GPL v3.0 开源许可声明
//

import SwiftUI

struct CreditsView: View {
    @State private var noticeText = "正在读取开源声明…"

    private struct CreditItem: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let authorAndLicense: String
        let contribution: String
        let url: String
    }

    private let items: [CreditItem] = [
        CreditItem(
            icon: "antenna.radiowaves.left.and.right",
            title: "CarrierSwitch（原版）",
            authorAndLicense: "campsv · GPL-3.0-or-later",
            contribution: "双卡 Carrier Bundle 符号链接切换核心引擎（CarrierEngine / CarrierTelephony）、CoreTelephony 活跃数据卡槽检测、原子替换与回滚不变量、0555 锁目录探测与主机测试集。",
            url: "https://github.com/campsv/CarrierSwitch"
        ),
        CreditItem(
            icon: "folder.fill",
            title: "WQ Files (WQAccess 0.9.75)",
            authorAndLicense: "Christoph Kolbicz (kolbicz) · GPL-3.0-or-later",
            contribution: "双通道沙盒访问层（worse_query + hotd0g）、LiveContainer App Group 路径修复以及安全权限/重命名/删除封装。",
            url: "https://github.com/kolbicz/WQFiles"
        ),
        CreditItem(
            icon: "key.fill",
            title: "hotd0g",
            authorAndLicense: "Simon Münch (lostfnm) · GPL-3.0-or-later",
            contribution: "基于 Siri VoiceShortcuts XPC 与 FileProvider 书签机制的免越狱沙盒访问底层方案。",
            url: "https://github.com/lostfnm/hotd0g"
        ),
        CreditItem(
            icon: "magnifyingglass",
            title: "worse_query",
            authorAndLicense: "Taj C (forcequitOS) · GPL-3.0-or-later",
            contribution: "基于 App Group Library/Caches 符号链接交换的 iOS 26.0–27.3 beta 1 沙盒访问通道。",
            url: "https://github.com/forcequitOS/worse_query"
        ),
        CreditItem(
            icon: "sparkles",
            title: "GlassKing & Samae",
            authorAndLicense: "talltze · Mikasa-san · GPL-3.0-or-later",
            contribution: "iOS 26 原生 SwiftUI Liquid Glass 容器封装、零模糊静态极光画布以及直接 clang/swiftc CI 构建范式参考。",
            url: "https://github.com/talltze/GlassKing"
        )
    ]

    var body: some View {
        ZStack {
            CSAuroraCanvas()

            List {
                Section {
                    ForEach(items) { item in
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.contribution)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if let link = URL(string: item.url) {
                                    Link(destination: link) {
                                        Label("访问上游 GitHub 仓库", systemImage: "arrow.up.right.square")
                                            .font(.footnote.weight(.medium))
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.body.weight(.semibold))
                                    Text(item.authorAndLicense)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: item.icon)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                } header: {
                    Text("上游项目与原作者致谢")
                } footer: {
                    Text("Apple、iPhone、iOS、中国移动、CMHK、CTM 等商标归各自权利人所有，本项目与其均无关联。")
                }

                Section("开源许可声明") {
                    DisclosureGroup {
                        Text("本项目以 GNU GPL v3.0-or-later 免费开源发布，完整保留全部上游版权与许可声明，并向所有人提供对应源码。")
                    } label: {
                        Label("GNU GPL v3.0 合规说明", systemImage: "checkmark.seal.fill")
                    }

                    DisclosureGroup {
                        Text(noticeText)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                    } label: {
                        Label("完整开源声明原文", systemImage: "doc.text")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
        }
        .navigationTitle("开源致谢")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> String in
                guard let path = Bundle.main.path(forResource: "OpenSourceNotice", ofType: "txt"),
                      let s = try? String(contentsOfFile: path, encoding: .utf8) else {
                    return "完整开源许可声明见应用包内 LICENSE 与 OpenSourceNotice.txt。"
                }
                return s
            }.value
            noticeText = loaded
        }
    }
}
