import PackagePlugin

/// Lists the pages before they're built, from the files that are there, so a new page never edits a list another one edits too.
@main struct ListPages: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        guard let files = target.sourceModule?.sourceFiles(withSuffix: "swift").map(\.url) else { return [] }
        let list = context.pluginWorkDirectoryURL.appending(path: "PageList.swift")
        return [.buildCommand(
            displayName: "List the pages", executable: try context.tool(named: "PageList").url,
            arguments: [list.path()] + files.map { $0.path() }, inputFiles: files, outputFiles: [list]
        )]
    }
}
