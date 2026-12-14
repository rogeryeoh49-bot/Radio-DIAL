import AppKit

enum AppIconAsset: String {
    case classicLight, classicDark, sunset, midnight

    static let appliedKey = "appIconApplied"
    static let changedNotification = Notification.Name("org.radiodial.macos.dockIconChanged")

    func image(in bundle: Bundle) -> NSImage? {
        let resource: (name: String, ext: String, directory: String?)
        switch self {
        case .classicLight: resource = ("RadioDial", "icns", nil)
        case .classicDark: resource = ("Radio-DIAL-Dark-TrueBlack-Silver-Grille", "png", "AppIcon")
        case .sunset: resource = ("Radio-DIAL-Vice-City-Sunset-Palms-Refined", "png", "AppIcon")
        case .midnight: resource = ("Radio-DIAL-Midnight-Lavender-Silver", "png", "AppIcon")
        }
        let image = bundle.url(forResource: resource.name, withExtension: resource.ext,
                               subdirectory: resource.directory).flatMap(NSImage.init(contentsOf:))
        guard self == .midnight, let image, let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return image
        }

        let icon = NSImage(size: NSSize(width: 128, height: 128))
        for pixels in [32, 64, 128, 256, 512] {
            guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.interpolationQuality = .high
            context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            guard let resized = context.makeImage() else { continue }
            let representation = NSBitmapImageRep(cgImage: resized)
            representation.size = icon.size
            icon.addRepresentation(representation)
        }
        let original = NSBitmapImageRep(cgImage: source)
        original.size = icon.size
        icon.addRepresentation(original)
        return icon
    }
}
