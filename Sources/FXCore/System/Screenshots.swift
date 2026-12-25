import Foundation

/// Finds the picture that macOS took of the screen last.
public enum Screenshots {
    private static let mark = "com.apple.metadata:kMDItemIsScreenCapture"
    private static let pictures: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "bmp"]

    /// - Parameter setting: `location` of `com.apple.screencapture`. Without a folder there, macOS uses the Desktop.
    public static func folder(setting: String?, home: String = NSHomeDirectory()) -> String {
        if let setting, let path = PathTools.parse(setting, relativeTo: home, home: home), PathTools.isFolder(path) { return path }
        return home + "/Desktop"
    }

    /// Blocking. Told by the note macOS leaves on them, because their names depend on the language and can be changed.
    public static func latest(in folder: String) throws -> String? {
        try FolderReader.read(folder)
            .filter { !$0.isFolder && pictures.contains(FileKind.fileExtension(of: $0.name).lowercased()) }
            .sorted { $0.modified > $1.modified }
            .first { Disk.attribute(mark, of: $0.path) != nil }?.path
    }
}
