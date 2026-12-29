//
//  CarrierSwitchApp.swift
//  RoamBuddy（漫游助手）—— 入口与三标签悬浮底栏
//
//  导航栏顺序：1. 漫游助手  2. 备份恢复  3. 设置
//

import SwiftUI
import UniformTypeIdentifiers

enum CSRootTab: Hashable {
    case switchCarrier
    case backups
    case settings
}

@main
struct CarrierSwitchApp: App {
    @StateObject private var model = CarrierSwitchModel()
    @StateObject private var updater = CSUpdateChecker()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(model)
                .environmentObject(updater)
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var model: CarrierSwitchModel
    @EnvironmentObject private var updater: CSUpdateChecker
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: CSRootTab = .switchCarrier

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("漫游助手", systemImage: "antenna.radiowaves.left.and.right", value: CSRootTab.switchCarrier) {
                NavigationStack {
                    SwitchCarrierView()
                }
            }

            Tab("备份恢复", systemImage: "clock.arrow.circlepath", value: CSRootTab.backups) {
                NavigationStack {
                    BackupManagementView(isRootTab: true)
                }
            }

            Tab("设置", systemImage: "gearshape.fill", value: CSRootTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .onChange(of: selectedTab) { _, _ in
            CSHaptic.light()
        }
        .background {
            Color.clear
                .sheet(isPresented: $model.showFolderPicker) {
                    CSDocumentPicker(
                        contentTypes: [.folder],
                        asCopy: false,
                        onPick: { url in
                            model.showFolderPicker = false
                            model.setCarrierFolder(url)
                        },
                        onCancel: {
                            model.showFolderPicker = false
                        }
                    )
                }
        }
        .overlay {
            Color.clear
                .allowsHitTesting(false)
                .sheet(item: $updater.presentedRelease) { release in
                    CSUpdateSheetView(release: release)
                }
        }
        .alert(item: $model.alert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("知道了"))
            )
        }
        .sheet(item: $model.operationSummary) { summary in
            OperationSummaryView(summary: summary)
        }
        .onAppear {
            model.start()
        }
        .task {
            await updater.checkOnLaunchIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refresh()
            }
        }
    }
}
