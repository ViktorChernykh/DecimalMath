//
//  DecimalsEncodingType.swift
//  DecimalMath
//
//  Created by Victor Chernykh on 26.10.2026.
//

/// The form used to encode `Decimals`.
public enum DecimalsEncodingType: Sendable {
	/// Preserve the stored units and scale. This is the default.
	case object
	/// Write the exact value as a number using `Decimal`.
	case number
}
