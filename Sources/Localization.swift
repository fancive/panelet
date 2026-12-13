import Foundation

func localized(_ key: String, _ arguments: CVarArg...) -> String {
    let pattern = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? pattern : String(format: pattern, arguments: arguments)
}

func presetSize(_ rect: CGRect) -> String {
    let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
    return localized("preset.size", percent.format(rect.width), percent.format(rect.height))
}
