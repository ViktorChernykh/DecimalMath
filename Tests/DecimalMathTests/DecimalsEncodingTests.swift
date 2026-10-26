import Foundation
import Testing
import DecimalMath

struct DecimalsEncodingTests {
	private struct Envelope: Encodable {
		let value: Decimals
		let list: [Decimals]
		let map: [String: Decimals]
	}

	@Test(
		"Object encoding preserves units and scale",
		arguments: [
			(14630, 3), (-14630, 3), (0, 2), (0, 18), (0, -18),
			(1, 0), (1, -18), (-9, -18), (Int.max, 0), (-Int.max, 18),
		],
		[nil, .object] as [DecimalsEncodingType?]
	)
	func objectPreservesStoredParts(
		parts: (units: Int, scale: Int),
		mode: DecimalsEncodingType?
	) throws {
		let encoder: JSONEncoder = .init()
		encoder.userInfo[.decimalsEncoding] = mode
		let value: Decimals = .init(units: parts.units, scale: parts.scale)
		let data: Data = try encoder.encode(value)
		let object: [String: Int] = try JSONDecoder().decode([String: Int].self, from: data)

		#expect(object == ["units": parts.units, "scale": parts.scale])
	}

	@Test(
		"Number encoding keeps the exact decimal value",
		arguments: [
			(14630, 3, "14.63"), (-14630, 3, "-14.63"),
			(9007199254740993, 8, "90071992.54740993"),
			(-9007199254740993, 8, "-90071992.54740993"),
			(9007199254740993, 0, "9007199254740993"),
			(123456789, 8, "1.23456789"),
			(1, 18, "0.000000000000000001"),
			(-Int.max, 18, "-9.223372036854775807"),
			(Int.max, 0, "9223372036854775807"),
			(-9, -18, "-9000000000000000000"),
			(0, 0, "0"), (0, 18, "0"), (0, -18, "0"),
		]
	)
	func numberPreservesExactValue(units: Int, scale: Int, expected: String) throws {
		let encoder: JSONEncoder = .init()
		encoder.userInfo[.decimalsEncoding] = DecimalsEncodingType.number
		let data: Data = try encoder.encode(Decimals(units: units, scale: scale))
		let actual: Decimal = try JSONDecoder().decode(Decimal.self, from: data)
		let expectedValue: Decimal = try #require(Decimal(string: expected))

		#expect(actual == expectedValue)
	}

	@Test(
		"Nested values inherit the encoder setting",
		arguments: [DecimalsEncodingType.object, .number]
	)
	func nestedValuesInheritSetting(mode: DecimalsEncodingType) throws {
		let value: Envelope = .init(
			value: Decimals(units: 14630, scale: 3),
			list: [Decimals(units: -123456789, scale: 8)],
			map: ["price": Decimals(units: 9007199254740993, scale: 8)]
		)
		let encoder: JSONEncoder = .init()
		encoder.outputFormatting = .sortedKeys
		encoder.userInfo[.decimalsEncoding] = mode
		let data: Data = try encoder.encode(value)
		let json: String = String(decoding: data, as: UTF8.self)
		let expected: String

		switch mode {
		case .object:
			expected = #"{"list":[{"scale":8,"units":-123456789}],"#
				+ #""map":{"price":{"scale":8,"units":9007199254740993}},"#
				+ #""value":{"scale":3,"units":14630}}"#
		case .number:
			expected = #"{"list":[-1.23456789],"map":{"price":90071992.54740993},"value":14.63}"#
		}

		#expect(json == expected)
	}

	@Test("A setting belongs to its own encoder")
	func encoderSettingsAreIndependent() throws {
		let objectEncoder: JSONEncoder = .init()
		objectEncoder.outputFormatting = .sortedKeys
		let numberEncoder: JSONEncoder = .init()
		numberEncoder.userInfo[.decimalsEncoding] = DecimalsEncodingType.number
		let value: Decimals = .init(units: 14630, scale: 3)
		let numberData: Data = try numberEncoder.encode(value)
		let objectData: Data = try objectEncoder.encode(value)
		let repeatedData: Data = try numberEncoder.encode(value)

		#expect(String(decoding: numberData, as: UTF8.self) == "14.63")
		#expect(String(decoding: objectData, as: UTF8.self) == #"{"scale":3,"units":14630}"#)
		#expect(repeatedData == numberData)
	}

	@Test("An unrelated setting type keeps the object form")
	func wrongSettingTypeUsesObject() throws {
		let encoder: JSONEncoder = .init()
		encoder.userInfo[.decimalsEncoding] = "number"
		let data: Data = try encoder.encode(Decimals(units: 0, scale: 2))
		let object: [String: Int] = try JSONDecoder().decode([String: Int].self, from: data)

		#expect(object == ["units": 0, "scale": 2])
	}

	@Test(
		"Encoder errors reach the caller without losing their identity",
		arguments: [EncodingFailure.units, .scale, .number]
	)
	private func encoderErrorsPropagate(failure: EncodingFailure) {
		let probe: EncodingProbe = .init()
		let encoder: FailingEncoder = .init(failure: failure, probe: probe)
		let value: Decimals = .init(units: 14630, scale: 3)

		#expect(throws: failure) {
			try value.encode(to: encoder)
		}

		let expectedCalls: [String] = failure == .scale ? ["units", "scale"] : [failure.rawValue]
		#expect(probe.calls == expectedCalls)
	}
}

private enum EncodingFailure: String, Error {
	case units
	case scale
	case number
}

/// Each test owns its probe. Container copies report calls to the same probe.
private final class EncodingProbe {
	var calls: [String] = []
}

private struct FailingEncoder: Encoder {
	private enum UnusedKey: String, CodingKey {
		case unused
	}

	let failure: EncodingFailure
	let probe: EncodingProbe

	var codingPath: [any CodingKey] { [] }
	var userInfo: [CodingUserInfoKey: Any] {
		[.decimalsEncoding: failure == .number ? DecimalsEncodingType.number : .object]
	}

	func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
		KeyedEncodingContainer(FailingContainer<Key>(failure: failure, probe: probe))
	}

	func unkeyedContainer() -> any UnkeyedEncodingContainer {
		fatalError("Decimals does not use an unkeyed container")
	}

	func singleValueContainer() -> any SingleValueEncodingContainer {
		FailingContainer<UnusedKey>(failure: failure, probe: probe)
	}
}

/// The two container protocols require primitive overloads; all use the same failure path.
private struct FailingContainer<Key: CodingKey>:
	KeyedEncodingContainerProtocol,
	SingleValueEncodingContainer
{
	let failure: EncodingFailure
	let probe: EncodingProbe

	var codingPath: [any CodingKey] { [] }

	func encodeNil(forKey key: Key) throws {
		fatalError("Decimals does not encode nil")
	}

	func encode(_ value: Bool, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: String, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Double, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Float, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Int, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Int8, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Int16, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Int32, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: Int64, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: UInt, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: UInt8, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: UInt16, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: UInt32, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode(_ value: UInt64, forKey key: Key) throws {
		try encodeField(key)
	}

	func encode<Value: Encodable>(_ value: Value, forKey key: Key) throws {
		try encodeField(key)
	}

	func nestedContainer<NestedKey: CodingKey>(
		keyedBy keyType: NestedKey.Type,
		forKey key: Key
	) -> KeyedEncodingContainer<NestedKey> {
		fatalError("Decimals does not create a nested container")
	}

	func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
		fatalError("Decimals does not create a nested unkeyed container")
	}

	func superEncoder() -> any Encoder {
		fatalError("Decimals does not use a super encoder")
	}

	func superEncoder(forKey key: Key) -> any Encoder {
		fatalError("Decimals does not use a super encoder")
	}

	func encodeNil() throws {
		fatalError("Decimals does not encode nil")
	}

	func encode(_ value: Bool) throws {
		try encodeNumber()
	}

	func encode(_ value: String) throws {
		try encodeNumber()
	}

	func encode(_ value: Double) throws {
		try encodeNumber()
	}

	func encode(_ value: Float) throws {
		try encodeNumber()
	}

	func encode(_ value: Int) throws {
		try encodeNumber()
	}

	func encode(_ value: Int8) throws {
		try encodeNumber()
	}

	func encode(_ value: Int16) throws {
		try encodeNumber()
	}

	func encode(_ value: Int32) throws {
		try encodeNumber()
	}

	func encode(_ value: Int64) throws {
		try encodeNumber()
	}

	func encode(_ value: UInt) throws {
		try encodeNumber()
	}

	func encode(_ value: UInt8) throws {
		try encodeNumber()
	}

	func encode(_ value: UInt16) throws {
		try encodeNumber()
	}

	func encode(_ value: UInt32) throws {
		try encodeNumber()
	}

	func encode(_ value: UInt64) throws {
		try encodeNumber()
	}

	func encode<Value: Encodable>(_ value: Value) throws {
		try encodeNumber()
	}

	private func encodeField(_ key: Key) throws {
		probe.calls.append(key.stringValue)

		if key.stringValue == failure.rawValue {
			throw failure
		}
	}

	private func encodeNumber() throws {
		probe.calls.append("number")
		throw failure
	}
}
