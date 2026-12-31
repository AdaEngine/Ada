#if os(macOS) || os(Windows) || os(Linux)
import Foundation

@MainActor
enum EditorCLIStore {
    static func execute(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) async throws {
        let operands = invocation.operands
        let flags = Set(invocation.options.keys).subtracting(["format"])
        let root = URL(fileURLWithPath: invocation.projectURL.path, isDirectory: true)
        func path(_ option: String) throws -> URL {
            guard let value = invocation.options[option] else { throw EditorCLIError.argument("Missing --\(option).") }
            return URL(fileURLWithPath: value, relativeTo: root).standardizedFileURL
        }
        func assetID() throws -> String {
            guard operands.count == 2, let id = UUID(uuidString: operands[1]) else {
                throw EditorCLIError.argument("Expected a Store asset UUID.")
            }
            return id.uuidString.lowercased()
        }
        do {
            switch operands.first {
            case "download" where flags == ["output"]:
                let destination = try path("output")
                let origin = try EditorStoreOrigin(server: EditorCloudAccount.configuredServer)
                report.details = try await origin.download(id: assetID(), to: destination)
                report.artifacts = [destination.path]
            case "mine" where operands.count == 1 && flags.isEmpty:
                let client = try EditorCloudAccount.shared.storePublisher()
                let items = try await client.mine()
                report.entries = try items.map { try summary($0, origin: client.origin) }
                report.details["count"] = String(items.count)
            case "publish", "update":
                guard flags == ["manifest", "dry-run"] || flags == ["manifest", "confirm-rights"] else {
                    throw EditorCLIError.argument("Use --manifest with either --dry-run or --confirm-rights.")
                }
                let id = try operands.first == "update" ? assetID() : nil
                guard id != nil || operands.count == 1 else { throw EditorCLIError.argument("Unexpected publish arguments.") }
                let manifest = try EditorStoreManifest(file: path("manifest"), updating: id != nil)
                if flags.contains("dry-run") {
                    report.details = [
                        "validation": "local", "operation": id == nil ? "publish" : "update",
                        "archiveBytes": String(manifest.archive?.count ?? 0)
                    ]
                    return
                }
                let client = try EditorCloudAccount.shared.storePublisher()
                report.details = try summary(await client.publish(manifest, updating: id), origin: client.origin)
            default: throw EditorCLIError.argument("Use 'store mine|download|publish|update'. See adastudio --help.")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as EditorCLIError {
            throw error
        } catch {
            throw EditorCLIError.environment("Store operation failed. Check the files, network and 'auth status'.")
        }
    }

    private static func summary(_ item: EditorCloudValue, origin: EditorStoreOrigin) throws -> [String: String] {
        guard let raw = item["id"].string, let id = UUID(uuidString: raw)?.uuidString.lowercased() else {
            throw EditorCLIError.environment("Invalid Store listing.")
        }
        var result = ["id": id, "url": origin.base + "/store/assets/" + id]
        for field in ["title", "version", "category", "assetType"] {
            result[field] = item[field].string?.components(separatedBy: .controlCharacters).joined()
        }
        return result
    }
}
#endif
