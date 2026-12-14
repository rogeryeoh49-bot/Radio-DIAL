import AppKit
import SwiftUI

@MainActor
final class AboutWindow {
    static var title: String { aboutText("About Radio Dial", "关于 Radio Dial") }
    private(set) var window: NSWindow?

    func show() {
        if window == nil {
            let about = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 468, height: 628),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
            about.title = Self.title
            about.identifier = NSUserInterfaceItemIdentifier("radio-dial-about")
            about.isReleasedWhenClosed = false
            about.contentView = NSHostingView(rootView: AboutView())
            window = about
        }
        guard let window else { return }
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private func aboutText(_ english: String, _ chinese: String) -> String {
    GTARadioStation.usesChinese ? chinese : english
}

private struct AboutView: View {
    @ObservedObject private var icons = AppIconManager.shared
    @State private var showingQRCode = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let qrCode = Bundle.main.url(forResource: "WeChatPayQRCode", withExtension: "png", subdirectory: "About")
        .flatMap(NSImage.init(contentsOf:))

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: icons.image ?? NSApp.applicationIconImage)
                .resizable().scaledToFit().frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("Radio Dial").font(.custom("Punctum-Regular", size: 42).weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 19)
            Text(aboutText("Designed and developed by Roger Yeoh", "由 Roger Yeoh 设计与开发"))
                .font(.system(size: 15))
                .padding(.top, 17)
            if let version {
                Text("\(aboutText("Version", "版本")) \(version)")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .padding(.top, 7)
            }

            HStack(spacing: 18) {
                link(aboutText("Contact Me", "联系我"), "mailto:rogeryeoh49@gmail.com", symbol: "envelope")
                link(aboutText("Project Home", "项目主页"), "https://github.com/rogeryeoh49-bot/Radio-DIAL", symbol: "globe")
                link("GitHub", "https://github.com/rogeryeoh49-bot", symbol: "chevron.left.forwardslash.chevron.right")
            }
            .font(.system(size: 13))
            .padding(.top, 15)

            VStack(spacing: 7) {
                Text(aboutText("No subscriptions. No paywalls. Just radio.", "不试用，无付费，纯粹的电台。"))
                    .fontWeight(.semibold)
                Text(aboutText("Built for radio lovers and GTA fans.", "为电台爱好者与 GTA 粉丝而打造。"))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 14))
            .padding(.top, 23)

            VStack(spacing: 10) {
                Text(aboutText("Special Thanks", "特别鸣谢")).font(.system(size: 14, weight: .semibold))
                link("Owluna", "https://space.bilibili.com/70589700")
                    .font(.system(size: 28, weight: .bold))
                Text(aboutText("Bilibili video resources and localization support.", "哔哩哔哩视频资源与本地化协作"))
                    .font(.system(size: 14)).foregroundStyle(.secondary)
            }
            .padding(.top, 39)

            if let qrCode {
                Button { showingQRCode.toggle() } label: {
                    Label(aboutText("Buy Me a Coffee", "请我喝杯咖啡"), systemImage: "cup.and.saucer")
                }
                .buttonStyle(.link)
                .font(.system(size: 14))
                .padding(.top, 31)
                .popover(isPresented: $showingQRCode) {
                    Image(nsImage: qrCode).resizable().scaledToFit()
                        .frame(width: 270, height: 288)
                        .offset(y: 9)
                        .frame(width: 230, height: 230)
                        .clipped()
                        .padding(12)
                        .accessibilityLabel(aboutText("WeChat Pay QR Code", "微信收款二维码"))
                }
            }

            Text("© 2026 Roger Yeoh")
                .font(.system(size: 14)).foregroundStyle(.secondary)
                .padding(.top, 23)
        }
        .multilineTextAlignment(.center)
        .frame(width: 468, height: 628)
    }

    private func link(_ title: String, _ destination: String, symbol: String? = nil) -> some View {
        Link(destination: URL(string: destination)!) {
            if let symbol { Label(title, systemImage: symbol) }
            else { Text(title) }
        }
    }
}
