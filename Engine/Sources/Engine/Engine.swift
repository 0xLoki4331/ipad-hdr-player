@_exported import AetherEngine
import AetherEngineSMB

extension SharedSource: ByteRangeSource {}

public extension SharedSource {
    /// A place in the file of its own, for the engine to read from. Closing it leaves the source open.
    nonisolated func reader() -> IOReader { SMBIOReader(source: self, ownsSource: false, discImageProbeEnabled: false) }
}
