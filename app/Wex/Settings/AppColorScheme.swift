/// The app's appearance setting.
enum AppColorScheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }
}
