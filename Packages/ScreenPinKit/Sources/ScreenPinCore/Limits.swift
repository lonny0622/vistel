/// Shared bounds on a source image and process-owned resources.
public enum Limits {
    public static let maxImagePixels = 40_000_000
    public static let maxImageEdge = 60_000
    public static let rasterBudgetBytes: UInt64 = 512 * 1_024 * 1_024
    public static let maxDocuments = 20
    public static let singleFrameTimeout: Duration = .seconds(3)
}
