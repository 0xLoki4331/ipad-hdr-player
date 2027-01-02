// What the listener gets, in words. No imports, so Tests/Marks/main.swift can check it without an iPad.

/// Where the sound goes.
enum SoundOutput {
    /// The iPad's own speakers, AirPods or Beats, other headphones, and everything else (HDMI, AirPlay).
    case speakers, spatialHeadphones, headphones, other
    /// Apple's own Spatial Audio can work here.
    var hasSpatialAudio: Bool { self == .speakers || self == .spatialHeadphones }
}

/// The line under the sound switch in Settings.
/// `pipeline` is the engine's `activeAudioDecoder`, e.g. "Stream-copy (EAC3+JOC Atmos)" or "TRUEHD → FLAC bridge".
/// `isAtmos` is the track's Dolby Digital Plus Atmos mark. `binaural` is headphone surround at work.
/// `spatial` is Apple's switch, nil where it does not reach the sound.
func nowHearing(channels: Int, pipeline: String, isAtmos: Bool, output: SoundOutput, spatial: Bool?, binaural: Bool) -> String {
    if channels == 1 { return "Mono" }
    if channels == 2 { return "Stereo" }
    // The engine says "silent" for the rare Atmos track that only its 5.1 part of can be played.
    let heights: String? = pipeline.contains("DTS:X") ? "DTS:X" : pipeline.contains("Atmos") && !pipeline.contains("silent") ? "Dolby Atmos" : nil
    // Dolby Digital Plus is the most HDMI and AirPlay take, and it stops at 5.1.
    let most = pipeline.contains("EAC3 bridge") ? min(channels, 6) : channels
    let layout = [6: "5.1", 8: "7.1"][most] ?? "\(most) channel"
    if binaural {
        return "Headphone surround, from " + (heights ?? (isAtmos ? "\(layout) (without the Atmos height)" : layout))
    }
    let source = heights ?? "\(layout) surround"
    if output == .headphones { return source + ", mixed down to stereo" }
    guard output.hasSpatialAudio, let spatial else { return source }
    return source + (spatial ? ", as Spatial Audio" : ", mixed down to stereo")
}
