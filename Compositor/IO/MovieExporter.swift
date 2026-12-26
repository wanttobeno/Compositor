import AVFoundation
import CoreImage

/// File › Export As… as a movie: the longest movie layer played through, with its sound, and the document flattened
/// around each of its frames as every other export flattens it. AVFoundation reads, times and encodes the frames.
enum MovieExporter {
    /// About how many bytes the movie takes at High; the others take their `share` of it.
    static func estimatedSize(_ snapshot: ProjectSnapshot, width: Int, height: Int) async throws -> Int64 {
        try await withSession(snapshot, width: width, height: height, over: .black) { try await $0.estimatedOutputFileLengthInBytes }
    }

    static func export(_ snapshot: ProjectSnapshot, width: Int, height: Int, quality: MovieQuality = .high, over background: CGColor,
                       to url: URL, progress: @escaping @Sendable (Double) async -> Void = { _ in }) async throws {
        try await withSession(snapshot, width: width, height: height, over: background) { session in
            // Apple's own medium and low presets shrink the picture; a smaller file to fit keeps its size. The encoder
            // runs over what it's given by about a sixth.
            if quality != .high {
                session.fileLengthLimit = Int64(Double(try await session.estimatedOutputFileLengthInBytes) * quality.share * 0.85)
            }
            // Written beside its place and moved in when whole, so a canceled export leaves what was there.
            let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("movie.mov")
            let watching = Task {
                while !Task.isCancelled {
                    await progress(Double(session.progress))
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            defer { watching.cancel() }
            session.outputURL = file
            session.outputFileType = .mov
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: CancellationError())
                    default:
                        continuation.resume(throwing: session.error ?? ExportError.encode)
                    }
                }
            }
            try Task.checkCancellation()
            _ = try FileManager.default.replaceItemAt(url, withItemAt: file)
        }
    }

    /// The export set up, with the movies' files open while `body` uses it.
    private static func withSession<T: Sendable>(_ snapshot: ProjectSnapshot, width: Int, height: Int, over background: CGColor,
                                                 _ body: (AVAssetExportSession) async throws -> T) async throws -> T {
        guard max(width, height) <= 8192 else { throw MovieExportError.tooLarge }
        var opened: [URL] = []
        defer { opened.forEach { $0.stopAccessingSecurityScopedResource() } }
        var movies: [(id: UUID, asset: AVURLAsset, range: CMTimeRange)] = []
        for layer in snapshot.movieLayers {
            guard let link = layer.movie else { continue }
            var stale = false
            guard let source = try? URL(resolvingBookmarkData: link.bookmark, options: [.withSecurityScope, .withoutUI],
                                        relativeTo: nil, bookmarkDataIsStale: &stale) else { throw MovieExportError.missing(layer.name) }
            if source.startAccessingSecurityScopedResource() { opened.append(source) }
            let asset = AVURLAsset(url: source)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let range = try? await track.load(.timeRange) else { throw MovieExportError.missing(layer.name) }
            movies.append((layer.id, asset, range))
        }
        guard let main = movies.max(by: { $0.range.duration < $1.range.duration }) else { throw ExportError.render }
        // Read as the canvas reads them, so the colors match it, HDR included. Shorter movies hold their last frame.
        let readers = movies.map { ($0.id, MovieFrameReader(asset: $0.asset), $0.range) }
        let exporter = ImageExporter()
        let composition = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AVMutableVideoComposition, Error>) in
            AVMutableVideoComposition.videoComposition(with: main.asset) { request in
                Task {
                    do {
                        var images = snapshot.images
                        for (id, reader, range) in readers {
                            let time = range.start + request.compositionTime - main.range.start
                            let image = try await reader.image(at: MovieFramePicker.frameTime(time, in: range))
                            images[id] = images[id].map { ImportedImage(image: image, thumbnail: $0.thumbnail, name: $0.name) }
                        }
                        let raster = try await exporter.render(ProjectSnapshot(manifest: snapshot.manifest, images: images,
                                                                               masks: snapshot.masks, animations: snapshot.animations))
                        let sized = try await exporter.resized(raster, width: Int(request.renderSize.width), height: Int(request.renderSize.height))
                        let rendered = CIImage(cgImage: try await exporter.flattened(sized, over: background))
                        request.finish(with: rendered, context: nil)
                    } catch {
                        request.finish(with: error)
                    }
                }
            } completionHandler: { composition, error in
                if let composition {
                    continuation.resume(returning: composition)
                } else {
                    continuation.resume(throwing: error ?? ExportError.encode)
                }
            }
        }
        // Encoders take even sides only. In standard range, as the canvas shows an HDR movie.
        composition.renderSize = CGSize(width: max(2, width & ~1), height: max(2, height & ~1))
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        // H.264 plays everywhere, but its export shrinks what's larger than 4K.
        let large = max(width, height) > 3840 || width * height > 9_000_000
        let preset = large ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: main.asset, presetName: preset) else { throw ExportError.encode }
        session.videoComposition = composition
        session.outputFileType = .mov
        return try await body(session)
    }
}

/// Reads a movie's frames one at a time. Several of an export's frames are drawn at once, and AVFoundation can't decode a
/// frame asked for twice over, as a movie holding its last one or slower than the longest is.
private actor MovieFrameReader {
    private let generator: AVAssetImageGenerator
    private var latest: Task<CGImage, Error>?
    init(asset: AVAsset) { generator = MovieFramePicker.frameGenerator(for: asset) }

    func image(at time: CMTime) async throws -> CGImage {
        let before = latest, generator = generator
        let task = Task {
            _ = try? await before?.value
            return try await generator.image(at: time).image
        }
        latest = task
        return try await task.value
    }
}

enum MovieQuality: String, CaseIterable {
    case high = "High", medium = "Medium", low = "Low"
    /// The localized name in the Export As sheet; its raw value stays English.
    var title: String {
        switch self {
        case .high: return String(localized: "High")
        case .medium: return String(localized: "Medium")
        case .low: return String(localized: "Low")
        }
    }
    /// Its file's size, next to High's.
    var share: Double {
        switch self {
        case .high: 1
        case .medium: 0.5
        case .low: 0.25
        }
    }
}

enum MovieExportError: LocalizedError {
    case missing(String), tooLarge
    var errorDescription: String? {
        switch self {
        case .tooLarge: String(localized: "MOV export supports up to 8,192 pixels per side. Export a smaller size.")
        case .missing(let name): String(format: String(localized: "The movie for “%@” can’t be found. Right-click its timeline to relink it, then export again."), name)
        }
    }
}

extension ProjectSnapshot {
    /// The movies an export plays, leaving out layers inside hidden folders.
    var movieLayers: [ProjectLayerRecord] {
        LayerHierarchy.visibleLayers(manifest.layers).filter { $0.movie != nil }
    }
}
