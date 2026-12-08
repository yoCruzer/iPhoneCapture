import Foundation

public enum MediaError: Error, Equatable, Sendable {
    case unreadableImage(Int)
    case incompatibleSize(Int)
    case tooFewImages
    case unsupportedVideo
    case invalidRange
    case noScroll
    case rendering
    case incomplete
    case storage
}
