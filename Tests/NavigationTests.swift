import Foundation

@main struct NavigationTests {
    static func main() {
        let pages = LensSection.allCases.flatMap(\.pages)
        precondition(LensSection.allCases.count == 8)
        precondition(LensSection.usage.pages == [.usage,.tools,.modelUsage,.accounts])
        precondition(StorageSection.allCases.count == 4)
        precondition(StorageSection.overview.pages == [.overview, .map])
        precondition(StorageSection.files.pages == [.folders, .large, .duplicates])
        precondition(StorageSection.containing(.map) == .overview)
        precondition(StorageSection.containing(.large) == .files)
        precondition(StorageSection.containing(.storageDev) == .developer)
        precondition(StorageSection.containing(.smartClean) == .clean)
        precondition(StorageSection.containing(.apps) == nil)
        precondition(LensSection.live.pages == [.processes, .services])
        precondition(Set(pages) == Set(LensPage.allCases) && pages.count == LensPage.allCases.count)
        precondition(Set(pages.map(\.mode)) == Set(ViewMode.allCases))
        precondition(LensPage.shortcuts.map(\.mode) == [.live, .macInfo, .overview, .map, .list,
                                                    .orphans, .largeFiles, .projects, .models, .launch])
        print("Navigation routes passed")
    }
}
