/// Keys for values stored in `UserDefaults` and read with `@AppStorage`.
enum PreferenceKey {
    /// The list of plans in the Plans window. On by default.
    static let showsPlanList = "showsPlanList"
    /// The path of the page last open in the Plans window.
    static let lastPlan = "lastPlan"
    /// Light, dark or what the Mac is set to, which is the default.
    static let appearance = "appearance"
}
