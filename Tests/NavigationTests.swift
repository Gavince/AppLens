import Foundation

@main struct NavigationTests {
    static func main() {
        let pages = LensSection.allCases.flatMap(\.pages)
        precondition(LensSection.allCases.count == 8)
        precondition(LensSection.usage.pages == [.usage,.tools,.modelUsage,.accounts])
        precondition(LensSection.live.pages == [.processes, .services])
        precondition(Set(pages) == Set(LensPage.allCases) && pages.count == LensPage.allCases.count)
        precondition(Set(pages.map(\.mode)) == Set(ViewMode.allCases))
        precondition(LensPage.shortcuts.map(\.mode) == [.live, .macInfo, .overview, .map, .list,
                                                    .orphans, .largeFiles, .projects, .models, .launch])
        print("Navigation routes passed")
    }
}
