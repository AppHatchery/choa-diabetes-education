//
//  InsulinDose.swift
//  choa-diabetes-education
//
//  Created by Maxwell Kapezi Jr on 23/10/2026.
//

import Foundation

/// How a calculated insulin dose is rounded, as recommended by the diabetes care team.
/// Rounding happens once, on the final dose: for meals + correction the exact parts are added first.
enum InsulinRoundingRule: Int, CaseIterable {
    case halfUnit = 0
    case wholeUnit = 1

    var title: String {
        switch self {
        case .halfUnit: return "CalculatorOnboarding.RoundingRule.halfUnit".localized()
        case .wholeUnit: return "CalculatorOnboarding.RoundingRule.wholeUnit".localized()
        }
    }

    var subtitle: String {
        switch self {
        case .halfUnit: return "CalculatorOnboarding.RoundingRule.halfUnit.subtitle".localized()
        case .wholeUnit: return "CalculatorOnboarding.RoundingRule.wholeUnit.subtitle".localized()
        }
    }

    /// Steps per unit of insulin
    fileprivate var stepsPerUnit: Int {
        switch self {
        case .halfUnit: return 2
        case .wholeUnit: return 1
        }
    }
}

/// An insulin dose kept as an exact fraction of units, so adding doses together isn't
/// affected by floating-point error before the final dose is rounded.
struct InsulinDose {
    let numerator: Int
    let denominator: Int

    static let zero = InsulinDose(numerator: 0, denominator: 1)

    /// Insulin for food: total carbs ÷ carb ratio
    static func food(totalCarbs: Int, carbRatio: Int) -> InsulinDose {
        guard carbRatio > 0 else { return .zero }
        return InsulinDose(numerator: totalCarbs, denominator: carbRatio)
    }

    /// No correction is given at or below this blood sugar, whatever the target
    static let noCorrectionMaxBloodSugar = 150

    /// Per the care team: no correction when blood sugar is 150 mg/dL or lower, or at or below target.
    /// e.g. 140 with a target of 100 → none, 180 with a target of 180 → none, 180 with a target of 100 → corrected.
    static func needsCorrection(bloodSugar: Int, targetBloodSugar: Int) -> Bool {
        bloodSugar > noCorrectionMaxBloodSugar && bloodSugar > targetBloodSugar
    }

    /// Insulin for high blood sugar: (blood sugar − target) ÷ correction factor.
    /// None is needed when `needsCorrection` is false.
    static func correction(bloodSugar: Int, targetBloodSugar: Int, correctionFactor: Int) -> InsulinDose {
        guard correctionFactor > 0, needsCorrection(bloodSugar: bloodSugar, targetBloodSugar: targetBloodSugar) else { return .zero }
        return InsulinDose(numerator: bloodSugar - targetBloodSugar, denominator: correctionFactor)
    }

    /// a/b + c/d = (a·d + c·b) / (b·d)
    /// Falls back to a close approximation instead of crashing if the exact fraction won't fit in an Int.
    static func + (lhs: InsulinDose, rhs: InsulinDose) -> InsulinDose {
        let (ad, o1) = lhs.numerator.multipliedReportingOverflow(by: rhs.denominator)
        let (cb, o2) = rhs.numerator.multipliedReportingOverflow(by: lhs.denominator)
        let (sum, o3) = ad.addingReportingOverflow(cb)
        let (bd, o4) = lhs.denominator.multipliedReportingOverflow(by: rhs.denominator)
        guard !(o1 || o2 || o3 || o4) else {
            return InsulinDose(approximating: lhs.exactUnitsDouble + rhs.exactUnitsDouble)
        }
        return InsulinDose(numerator: sum, denominator: bd)
    }

    var exactUnits: Float {
        Float(exactUnitsDouble)
    }

    fileprivate var exactUnitsDouble: Double {
        guard denominator > 0 else { return 0 }
        return Double(numerator) / Double(denominator)
    }

    /// Rounds to the nearest step, halfway rounding up.
    /// Whole unit: .5 and up rounds up. Half unit: up to .24 rounds down, .25–.74 goes to .5, .75 and up rounds up.
    /// Integer math keeps the boundaries exact, so a dose of exactly 10.25 isn't read as 10.2499.
    func roundedUnits(using rule: InsulinRoundingRule) -> Float {
        guard denominator > 0 else { return 0 }
        let stepsPerUnit = rule.stepsPerUnit
        // Overflow-checked: a huge entry (e.g. 19 digits pasted into a field) must not crash the app.
        let (scaled, o1) = (2 * stepsPerUnit).multipliedReportingOverflow(by: numerator)
        let (dividend, o2) = scaled.addingReportingOverflow(denominator)
        let (divisor, o3) = denominator.multipliedReportingOverflow(by: 2)
        guard !(o1 || o2 || o3) else {
            let steps = (exactUnitsDouble * Double(stepsPerUnit)).rounded(.toNearestOrAwayFromZero)
            return Float(steps / Double(stepsPerUnit))
        }
        return Float(dividend / divisor) / Float(stepsPerUnit)
    }

    /// "2.34 units" for a part that's rounded later as part of a total, otherwise the rounded "2.5 units".
    /// Exactly one reads "1 unit"; everything else, 0 and 1.5 included, stays plural.
    func displayText(rounded: Bool, using rule: InsulinRoundingRule) -> String {
        let units = rounded ? roundedUnits(using: rule).cleanString : exactUnits.preciseString
        return "\(units) \(units == "1" ? "unit" : "units")"
    }
}

private extension InsulinDose {
    /// Nearest thousandth of a unit; only used when the exact fraction would overflow.
    /// (In an extension so the struct keeps its memberwise initializer.)
    init(approximating units: Double) {
        let thousandths = (units * 1000).rounded()
        let limit = Double(Int.max / 4)
        self.init(numerator: thousandths.isFinite ? Int(min(max(thousandths, -limit), limit)) : 0, denominator: 1000)
    }
}

/// Input rules shared by every calculator text field.
enum CalculatorInput {
    /// Up to 6 digits (999,999), far more than any real carb count, blood sugar, ratio or factor.
    /// Keeping entries short also keeps InsulinDose's integer math far from overflowing.
    static let maxDigits = 6

    /// For `textField(_:shouldChangeCharactersIn:replacementString:)`: digits only, at most `maxDigits` of them.
    static func allowsChange(to currentText: String?, in range: NSRange, replacement: String) -> Bool {
        guard replacement.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        let current = currentText ?? ""
        guard let swiftRange = Range(range, in: current) else { return false }
        return current.replacingCharacters(in: swiftRange, with: replacement).count <= maxDigits
    }
}
