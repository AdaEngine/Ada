import Foundation
import StormPassScene

@main
struct Player {
    @MainActor static func main() async {
        do {
            try await StormPass.run()
        } catch {
            FileHandle.standardError.write(Data("Storm Pass — \(error)\n".utf8))
            exit(1)
        }
    }
}
