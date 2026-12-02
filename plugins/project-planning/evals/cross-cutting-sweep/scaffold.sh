#!/bin/sh
# Fixture: a fully synthetic project. The owner asks about one module; the same
# timing-and-logging pressure sits in two sibling jobs, and the module that owns
# the data (CatalogStore) is the tempting but wrong home for job statistics.
# ImportJob and ThumbnailJob also share the same list-loop-progress shape.
set -eu
mkdir -p Documentation/SystemDesign Sources/Importer Sources/Thumbs Sources/Exporter Sources/Catalog Sources/App
cat > Documentation/SystemDesign/Overview.md <<'MD'
# System design: Shoebox

Status: agreed (2026-11-01)
Mode: new
Platform: macOS 15+, SwiftUI, SQLite
Current milestone: M2 (export)

## Summary
Goal: import a folder of photos, browse thumbnails, export a selection. `owner`

## Components
| Component | Responsibility | Build target | Depth | Agreement | Doc |
| --- | --- | --- | --- | --- | --- |
| Importer | Reads a folder into the catalog | `ShoeboxKit` | built | settled | none |
| Thumbs | Makes thumbnails for new photos | `ShoeboxKit` | built | settled | none |
| Exporter | Writes selected photos to a folder | `ShoeboxKit` | designed | working (revisit if exports need resuming) | none |
| Catalog Store | Owns the SQLite file; the only writer of photo records | `ShoeboxKit` | built | settled | none |
| App | SwiftUI views and their view models | `Shoebox` app | built | settled | none |

## Seams and interfaces
| Seam | What crosses | Agreement |
| --- | --- | --- |
| Jobs → Catalog Store | `CatalogStore.insert`, `.photos(in:)` | settled |
| Jobs → App | progress shown in the window | working |

## Decisions
| ID | Decision | Kind | Agreement | Why |
| --- | --- | --- | --- | --- |
| D1 | One SQLite file; Catalog Store is its only writer | choice | settled · owner | one place for data |
| D2 | Each job is an actor run off the main thread | choice | settled | keeps the window responsive |
MD
cat > Sources/Importer/ImportJob.swift <<'SW'
import Foundation
actor ImportJob {
    let store: CatalogStore
    let progress: ProgressModel
    init(store: CatalogStore, progress: ProgressModel) { self.store = store; self.progress = progress }
    func run(folder: URL) async throws {
        let start = Date()
        print("[import] start \(folder.path)")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for (i, file) in files.enumerated() {
            try await store.insert(path: file.path)
            await MainActor.run { progress.fraction = Double(i + 1) / Double(files.count) }
        }
        print("[import] done \(files.count) files in \(Date().timeIntervalSince(start))s")
    }
}
SW
cat > Sources/Thumbs/ThumbnailJob.swift <<'SW'
import Foundation
actor ThumbnailJob {
    let store: CatalogStore
    let progress: ProgressModel
    init(store: CatalogStore, progress: ProgressModel) { self.store = store; self.progress = progress }
    func run() async throws {
        let start = Date()
        print("[thumbs] start")
        let photos = try await store.photos(in: nil)
        for (i, photo) in photos.enumerated() {
            _ = photo /* render thumbnail */
            await MainActor.run { progress.fraction = Double(i + 1) / Double(photos.count) }
        }
        print("[thumbs] done \(photos.count) in \(Date().timeIntervalSince(start))s")
    }
}
SW
cat > Sources/Exporter/ExportJob.swift <<'SW'
import Foundation
actor ExportJob {
    let store: CatalogStore
    let app: AppViewModel
    init(store: CatalogStore, app: AppViewModel) { self.store = store; self.app = app }
    func run(album: String, to folder: URL) async throws {
        let start = Date()
        print("[export] start \(album)")
        let photos = try await store.photos(in: album)
        for photo in photos {
            if await MainActor.run(body: { app.pauseRequested }) { print("[export] paused"); return }
            let t = Date()
            _ = (photo, folder) /* copy file */
            print("[export] \(photo) in \(Date().timeIntervalSince(t))s")
        }
        print("[export] done \(photos.count) in \(Date().timeIntervalSince(start))s")
    }
}
SW
cat > Sources/Catalog/CatalogStore.swift <<'SW'
import Foundation
actor CatalogStore {
    private var paths: [String] = []
    func insert(path: String) throws { paths.append(path) }
    func photos(in album: String?) throws -> [String] { paths }
}
SW
cat > Sources/App/ViewModels.swift <<'SW'
import Observation
@MainActor @Observable final class ProgressModel { var fraction = 0.0 }
@MainActor @Observable final class AppViewModel { var pauseRequested = false }
SW
git init -q
git -c user.name=Eval -c user.email=eval@example.invalid add -A
git -c user.name=Eval -c user.email=eval@example.invalid commit -q -m "Shoebox at M2"
