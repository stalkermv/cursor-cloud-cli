import Foundation

@main
struct CursorCloudMain {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let app = CLIApplication(arguments: args)
        let exitCode = await app.run()
        exit(exitCode)
    }
}
