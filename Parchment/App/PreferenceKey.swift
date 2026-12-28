/// Keys for values stored in `UserDefaults` and read with `@AppStorage`.
enum PreferenceKey {
    /// The list of plans and the inspector in the Plans window. Both on by default.
    static let showsPlanList = "showsPlanList"
    static let showsPlanInspector = "showsPlanInspector"
    /// The path of the page last open in the Plans window.
    static let lastPlan = "lastPlan"
}
