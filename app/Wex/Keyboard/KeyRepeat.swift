/// Timing for a held key: the first repeat after `delay`, then one every `interval`.
struct KeyRepeat: Equatable {
    var isOn = true
    var delay: Duration = .milliseconds(400)
    var interval: Duration = .milliseconds(40)
}

/// Timing for the key bar's arrow joystick.
struct JoystickTiming: Equatable {
    var delay: Duration = .milliseconds(320)
    var vertical: Duration = .milliseconds(90)
    var horizontal: Duration = .milliseconds(55)
}
