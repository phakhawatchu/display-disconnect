import AppKit
let path = CommandLine.arguments[1]
let bundle = Bundle(path: path)!
let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as! String
let resource = bundle.path(forResource: name, ofType: "icns")!
let icon = NSImage(contentsOfFile: resource)!
precondition(icon.representations.count > 0)
print("Bundle icon: \(resource), \(icon.representations.count) representations")
let resolved = NSWorkspace.shared.icon(forFile: path)
resolved.size = NSSize(width: 256, height: 256)
let bitmap = NSBitmapImageRep(data: resolved.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print("Saved macOS-resolved bundle icon")
