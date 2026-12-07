/// Input device preferences (#44). Empty until that feature lands.
///
/// The `settings.json` field for this feature; see `Settings`. Give each new
/// field a default and decode it in `init(from:)` with
/// `decodeIfPresent(…) ?? default`, so older files and `{}` still load.
struct AudioSettings: Codable, Equatable {
    /// Fork (fork-024): the UID of the microphone chosen in the panel; nil
    /// for the system's input.
    var microphone: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone)
    }
}
