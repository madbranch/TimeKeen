import AppKit

// Run from the project root. Keep the web and launch images in sync with Icon Composer.
let source = URL(fileURLWithPath: "AppIcon.icon/Assets/Helmet.svg")
let settings = try Data(contentsOf: URL(fileURLWithPath: "AppIcon.icon/icon.json"))
let icon = try JSONSerialization.jsonObject(with: settings) as? [String: Any]
guard let fill = icon?["fill"] as? [String: [String]],
      let stops = fill["linear-gradient"], stops.count == 2 else {
    fatalError("Expected a two-colour gradient in AppIcon.icon")
}

func colour(_ stop: String) -> String {
    let rgba = stop.dropFirst("srgb:".count).split(separator: ",").compactMap { Double($0) }
    precondition(stop.hasPrefix("srgb:") && rgba.count == 4 && rgba[3] == 1)
    return "#" + rgba.prefix(3).map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined()
}

let document = try XMLDocument(contentsOf: source)
guard let svg = document.rootElement(),
      let defs = svg.elements(forName: "defs").first,
      let helmet = svg.elements(forName: "path").first,
      let paint = helmet.attribute(forName: "fill") else {
    fatalError("Expected a helmet path and clock mask in \(source.lastPathComponent)")
}
let outline = helmet.attribute(forName: "d")
outline?.stringValue = outline?.stringValue?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
try Data(contentsOf: source).write(to: URL(fileURLWithPath: "docs/assets/icon helmet only.svg"))
defs.addChild(try XMLElement(xmlString: """
    <linearGradient id="gradient" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="1024">
        <stop offset="0" stop-color="\(colour(stops[0]))"/>
        <stop offset="1" stop-color="\(colour(stops[1]))"/>
    </linearGradient>
    """))

func export(_ file: String, sizes: [(Int, String)]) throws {
    let text = svg.xmlString(options: [.nodePrettyPrint, .nodeCompactEmptyElement]) + "\n"
    try text.write(toFile: file, atomically: true, encoding: .utf8)
    // AppKit renders the SVG mask, including the transparent clock hands.
    guard let tiff = NSImage(contentsOfFile: file)?.tiffRepresentation else {
        fatalError("Could not render \(file)")
    }
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tiff")
    try tiff.write(to: scratch)
    defer { try? FileManager.default.removeItem(at: scratch) }
    for (size, path) in sizes {
        // AppKit includes multiple resolutions in the TIFF. Export a single frame.
        try magick(scratch.path + "[0]", "-resize", "\(size)x\(size)", "-strip", path)
    }
}

func magick(_ arguments: String...) throws {
    let process = try Process.run(URL(fileURLWithPath: "/usr/bin/env"), arguments: ["magick"] + arguments)
    process.waitUntilExit()
    precondition(process.terminationStatus == 0, "ImageMagick export failed")
}

// The launch image puts the gradient inside the helmet against a transparent canvas.
let launch = "TimeKeen/Assets.xcassets/LaunchScreen.imageset"
paint.stringValue = "url(#gradient)"
try export("launchscreen.svg", sizes: [
    (200, "\(launch)/launchscreen.png"), (400, "\(launch)/launchscreen_2x.png"),
    (600, "\(launch)/launchscreen_3x.png")
])

paint.stringValue = "white"
svg.insertChild(try XMLElement(xmlString: """
    <rect width="1024" height="1024" fill="url(#gradient)"/>
    """), at: 1)
try export("docs/assets/icon.svg", sizes: [
    (1024, "docs/assets/icon.png"), (512, "docs/android-chrome-512x512.png"),
    (192, "docs/android-chrome-192x192.png"), (180, "docs/apple-touch-icon.png"),
    (32, "docs/favicon-32x32.png"), (16, "docs/favicon-16x16.png")
])
try magick("docs/assets/icon.png", "-define", "icon:auto-resize=16,32,48", "docs/favicon.ico")
