import Darwin
import Foundation
import RouterCore

/// A local, versioned file for a single user's rules. The preview never opens it.
public struct FileRuleStore: RuleStore {
    private struct Header: Decodable { let version: Int }
    private struct Document: Codable {
        let version: Int
        let book: RuleBook
    }

    private static let version = 1
    public let file: URL

    public init(directory: URL) {
        file = directory.appendingPathComponent("routes.json")
    }

    public static func applicationSupport() throws -> Self {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: false)
        return Self(directory: root.appendingPathComponent("HotkeyRouterDevelopment", isDirectory: true))
    }

    public func load() throws -> RuleBook {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return RuleBook()
        }
        let decoder = JSONDecoder()
        do {
            let header = try decoder.decode(Header.self, from: data)
            guard header.version == Self.version else {
                throw StorageFailure.unsupportedVersion(header.version)
            }
            let book = try decoder.decode(Document.self, from: data).book
            guard book.isValid else { throw StorageFailure.corrupted }
            return book
        } catch is DecodingError {
            throw StorageFailure.corrupted
        }
    }

    public func save(_ next: RuleBook, replacing previous: RuleBook) throws {
        guard next.isValid else { throw StorageFailure.corrupted }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Lock the stable sibling, not the inode that atomic replacement will retire.
        let lock = directory.appendingPathComponent(".routes.lock")
        let fd = open(lock.path, O_CREAT | O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK,
                      0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard try load() == previous else { throw StorageFailure.changedOnDisk }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: Self.version, book: next))
        try data.write(to: file, options: .atomic)
    }
}
