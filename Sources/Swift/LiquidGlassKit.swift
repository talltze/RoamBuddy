//
//  LiquidGlassKit.swift
//  CarrierSwitch —— iOS 26 原生液态玻璃视觉体系与静态极光画布
//
//  设计参考 GlassKing (talltze/GlassKing) 与 Samae (Mikasa-san/Samae, GPL-3.0)。
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 品牌与仓库常量

enum CSBrand {
    static let name = "漫游助手"
    static let englishName = "RoamBuddy"
    static let subtitle = "液态玻璃双卡运营商切换 · SA 漫游专项"
    static let bundleID = "com.talltze.roambuddy"
    static let repoDisplay = "talltze/RoamBuddy"
    static let repoURL = URL(string: "https://github.com/talltze/RoamBuddy")!
    static let releasesURL = URL(string: "https://github.com/talltze/RoamBuddy/releases")!
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/talltze/RoamBuddy/releases/latest")!
    static let upstreamDisplay = "campsv/CarrierSwitch"
    static let upstreamURL = URL(string: "https://github.com/campsv/CarrierSwitch")!

    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}

// MARK: - iOS 26 原生 Liquid Glass 封装

struct CSGlassContainer<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            content()
        }
    }
}

extension View {
    func csGlassSurface(cornerRadius: CGFloat = 24, interactive: Bool = false,
                        clear: Bool = false, tint: Color? = nil) -> some View {
        let base: Glass = clear ? .clear : .regular
        let tinted = tint.map { base.tint($0) } ?? base
        return self.glassEffect(interactive ? tinted.interactive() : tinted,
                                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    func csGlassCapsule(interactive: Bool = true, clear: Bool = false, tint: Color? = nil) -> some View {
        let base: Glass = clear ? .clear : .regular
        let tinted = tint.map { base.tint($0) } ?? base
        return self.glassEffect(interactive ? tinted.interactive() : tinted, in: Capsule())
    }

    func csGlassCircle(interactive: Bool = true, clear: Bool = false, tint: Color? = nil) -> some View {
        let base: Glass = clear ? .clear : .regular
        let tinted = tint.map { base.tint($0) } ?? base
        return self.glassEffect(interactive ? tinted.interactive() : tinted, in: Circle())
    }

    func csGlassMorph<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        self.glassEffectID(id, in: namespace).glassEffectTransition(.matchedGeometry)
    }
}

// MARK: - 触觉反馈

enum CSHaptic {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func soft() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - 静态极光氛围色调主题（纯 GPU 静态渲染，零模糊、零耗电）

enum CSAuroraTheme: String, CaseIterable, Identifiable {
    case pureMinimal
    case skyBlue
    case auroraMint
    case warmAmber

    static let storageKey = "CSAuroraTheme"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pureMinimal: return "纯净极简"
        case .skyBlue: return "晴空冰蓝"
        case .auroraMint: return "极光薄荷"
        case .warmAmber: return "暖阳琥珀"
        }
    }

    var colors: [Color] {
        switch self {
        case .skyBlue:
            return [
                Color(red: 0.14, green: 0.46, blue: 0.98),
                Color(red: 0.22, green: 0.80, blue: 0.94),
                Color(red: 0.48, green: 0.30, blue: 0.96)
            ]
        case .auroraMint:
            return [
                Color(red: 0.09, green: 0.72, blue: 0.56),
                Color(red: 0.20, green: 0.78, blue: 0.94),
                Color(red: 0.23, green: 0.51, blue: 0.96)
            ]
        case .warmAmber:
            return [
                Color(red: 0.96, green: 0.62, blue: 0.08),
                Color(red: 0.98, green: 0.44, blue: 0.52),
                Color(red: 0.95, green: 0.46, blue: 0.16)
            ]
        case .pureMinimal:
            return [
                Color(red: 0.56, green: 0.64, blue: 0.74),
                Color(red: 0.70, green: 0.76, blue: 0.84),
                Color(red: 0.48, green: 0.54, blue: 0.64)
            ]
        }
    }
}

struct CSAuroraCanvas: View {
    var colors: [Color]? = nil
    @Environment(\.colorScheme) private var scheme
    @AppStorage(CSAuroraTheme.storageKey) private var themeRaw: String = CSAuroraTheme.pureMinimal.rawValue

    private var palette: [Color] {
        if let colors, !colors.isEmpty { return colors }
        return (CSAuroraTheme(rawValue: themeRaw) ?? .pureMinimal).colors
    }

    private var primary: Color { palette.first ?? .blue }
    private var secondary: Color { palette.count > 1 ? palette[1] : .cyan }
    private var tertiary: Color { palette.count > 2 ? palette[2] : Color(red: 0.46, green: 0.34, blue: 0.96) }

    var body: some View {
        let dark = (scheme == .dark)
        let baseColor = dark
            ? Color(red: 0.04, green: 0.05, blue: 0.09)
            : Color(red: 0.94, green: 0.96, blue: 0.99)

        ZStack {
            baseColor

            RadialGradient(
                stops: [
                    .init(color: primary.opacity(dark ? 0.30 : 0.20), location: 0.0),
                    .init(color: primary.opacity(dark ? 0.12 : 0.07), location: 0.48),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.16, y: 0.08),
                startRadius: 8,
                endRadius: 340
            )

            RadialGradient(
                stops: [
                    .init(color: secondary.opacity(dark ? 0.24 : 0.17), location: 0.0),
                    .init(color: secondary.opacity(dark ? 0.09 : 0.06), location: 0.50),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.88, y: 0.34),
                startRadius: 8,
                endRadius: 320
            )

            RadialGradient(
                stops: [
                    .init(color: tertiary.opacity(dark ? 0.20 : 0.13), location: 0.0),
                    .init(color: tertiary.opacity(dark ? 0.07 : 0.04), location: 0.52),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.28, y: 0.88),
                startRadius: 8,
                endRadius: 340
            )
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - 通用视觉元件

struct CSAppLogoMark: View {
    var size: CGFloat = 60

    private static let cachedLogo: UIImage? = {
        guard let path = Bundle.main.path(forResource: "AppLogo", ofType: "png") else { return nil }
        return UIImage(contentsOfFile: path)
    }()

    var body: some View {
        Group {
            if let img = Self.cachedLogo {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.blue, .cyan, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.235, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.65), .white.opacity(0.14), .white.opacity(0.32)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        }
        .shadow(color: Color.cyan.opacity(0.24), radius: size * 0.22, y: size * 0.08)
        .accessibilityHidden(true)
    }
}

struct CSIconBadge: View {
    let systemName: String
    let colors: [Color]
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
            Image(systemName: systemName)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

private enum CSCarrierLogoCache {
    private static let lock = NSLock()
    private static var images: [String: UIImage] = [:]

    static func image(named name: String) -> UIImage? {
        lock.lock()
        if let cached = images[name] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let path = Bundle.main.path(forResource: name, ofType: "png"),
              let img = UIImage(contentsOfFile: path) else {
            return nil
        }
        lock.lock()
        images[name] = img
        lock.unlock()
        return img
    }
}

struct CSCarrierLogoBadge: View {
    let resourceName: String?
    let fallbackSystemName: String
    let fallbackColors: [Color]
    var size: CGFloat = 32

    var body: some View {
        if let resourceName, let img = CSCarrierLogoCache.image(named: resourceName) {
            let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            ZStack {
                Color.white
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.10)
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 0.6)
            }
            .shadow(color: Color.black.opacity(0.10), radius: 3, y: 1)
            .accessibilityHidden(true)
        } else {
            CSIconBadge(systemName: fallbackSystemName, colors: fallbackColors, size: size)
        }
    }
}

struct CSGitHubIcon: View {
    var body: some View {
        Group {
            if let path = Bundle.main.path(forResource: "GitHubMark", ofType: "png"),
               let mark = UIImage(contentsOfFile: path) {
                Image(uiImage: mark)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
            }
        }
        .foregroundStyle(.primary)
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

struct CSPulseDot: View {
    let color: Color
    var active: Bool = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            if active {
                Circle()
                    .fill(color.opacity(0.35))
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1.35 : 0.75)
                    .opacity(pulse ? 0.0 : 0.9)
                    .onAppear {
                        pulse = false
                        withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                            pulse = true
                        }
                    }
                    .onDisappear { pulse = false }
            } else {
                Circle()
                    .fill(color.opacity(0.22))
                    .frame(width: 13, height: 13)
            }
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .frame(width: 14, height: 14)
    }
}

struct CSSectionCard<Content: View>: View {
    var header: String? = nil
    var footer: String? = nil
    var cornerRadius: CGFloat = 24
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let header {
                Text(header)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 14)
            }

            VStack(spacing: 0) {
                content()
            }
            .csGlassSurface(cornerRadius: cornerRadius, interactive: false)

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
            }
        }
    }
}

struct CSRowDivider: View {
    var leading: CGFloat = 55

    var body: some View {
        Divider()
            .opacity(0.42)
            .padding(.leading, leading)
    }
}

struct CSShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct CSDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let asCopy: Bool
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = asCopy
            ? UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
            : UIDocumentPickerViewController(forOpeningContentTypes: contentTypes)
        controller.allowsMultipleSelection = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            } else {
                onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
