/// Shared bounds on a source image and process-owned resources.
public enum Limits {
    public static let maxImagePixels = 40_000_000
    public static let maxImageEdge = 60_000
    public static let rasterBudgetBytes: UInt64 = 512 * 1_024 * 1_024
    public static let maxEncodedBytes = 192 * 1_024 * 1_024
    public static let maxRecoveryBytes: UInt64 = 1_024 * 1_024 * 1_024
    public static let maxManifestBytes = 16 * 1_024 * 1_024
    public static let maxDocuments = 20
    public static let maxHistoryCommands = 100
    public static let maxPendingReceipts = 512
    public static let maxAnnotations = 2_000
    public static let maxPreviewEdge = 2_048
    public static let maxOCRPixels = 12_000_000
    public static let maxLiveTextEdge = 4096
    public static let analysisTimeout: Duration = .seconds(10)
    public static let singleFrameTimeout: Duration = .seconds(3)
}
