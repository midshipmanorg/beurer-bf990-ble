import Foundation

/// 16-bit UUIDs of the services and characteristics the BF 990 uses (Bluetooth SIG, plus Beurer's FFFF service).
public enum GATT {
    public static let serviceWeightScale: UInt16 = 0x181D
    public static let serviceBodyComposition: UInt16 = 0x181B
    public static let serviceUserData: UInt16 = 0x181C
    public static let serviceDeviceInfo: UInt16 = 0x180A
    public static let serviceBattery: UInt16 = 0x180F
    public static let serviceCurrentTime: UInt16 = 0x1805
    public static let serviceBeurer: UInt16 = 0xFFFF

    public static let weightMeasurement: UInt16 = 0x2A9D
    public static let bodyComposition: UInt16 = 0x2A9C
    public static let userControlPoint: UInt16 = 0x2A9F
    public static let battery: UInt16 = 0x2A19
    public static let currentTime: UInt16 = 0x2A2B
    public static let manufacturer: UInt16 = 0x2A29
    public static let model: UInt16 = 0x2A24
    public static let serial: UInt16 = 0x2A25
    public static let firmware: UInt16 = 0x2A26
    public static let hardware: UInt16 = 0x2A27
    public static let software: UInt16 = 0x2A28
    public static let weightFeature: UInt16 = 0x2A9E
    public static let bodyFeature: UInt16 = 0x2A9B
    public static let firstName: UInt16 = 0x2A8A
    public static let dateOfBirth: UInt16 = 0x2A85
    public static let gender: UInt16 = 0x2A8C
    public static let height: UInt16 = 0x2A8E
    public static let dbChangeIncrement: UInt16 = 0x2A99
    public static let userIndex: UInt16 = 0x2A9A
    public static let registeredUsers: UInt16 = 0x2B37

    /// Beurer FFF2: activity level 1–5 (0xFF while unset).
    public static let beurerActivity: UInt16 = 0xFFF2
    /// Beurer FFF5: visceral fat, metabolic rates, bone, fat-free mass, protein, muscle incl. organs, metabolic age.
    public static let beurerExtra: UInt16 = 0xFFF5
    /// Beurer FFF7: fat and muscle percentage per body segment.
    public static let beurerSegments: UInt16 = 0xFFF7
    /// Beurer FFF8: impedances; the last packet of a weighing.
    public static let beurerImpedance: UInt16 = 0xFFF8
}

/// Gender as written to 0x2A8C.
public enum Sex: Int, Codable, Sendable, CaseIterable {
    case male = 0, female = 1, unspecified = 2
}

public enum ScaleError: LocalizedError, Equatable {
    case short(String)
    case unsuccessful
    case unexpected(String)
    case ucp(String)

    public var errorDescription: String? {
        switch self {
        case .short(let what): "\(what): packet too short"
        case .unsuccessful: "measurement unsuccessful (0xFFFF)"
        case .unexpected(let s): s
        case .ucp(let s): s
        }
    }
}

/// A decoded Weight Measurement (0x2A9D).
public struct Weight: Equatable, Sendable {
    public var weightKg = 0.0
    public var time: Date?
    public var userID = -1  // -1 = not sent, 0xFF = unknown user
    public var bmi = 0.0
    public var heightM = 0.0
    public init(weightKg: Double = 0, time: Date? = nil, userID: Int = -1, bmi: Double = 0, heightM: Double = 0) {
        self.weightKg = weightKg; self.time = time; self.userID = userID; self.bmi = bmi; self.heightM = heightM
    }
}

/// A decoded Body Composition Measurement (0x2A9C); fields not sent are 0.
public struct Body: Equatable, Sendable {
    public var fatPct = 0.0
    public var time: Date?
    public var userID = -1
    public var basalKJ = 0.0
    public var musclePct = 0.0
    public var muscleKg = 0.0
    public var fatFreeKg = 0.0
    public var softLeanKg = 0.0
    public var waterKg = 0.0
    public var impedanceOhm = 0.0
    public var weightKg = 0.0
    public var heightM = 0.0
    /// Flag bit 12: the record continues in the next packet.
    public var more = false
    public init(fatPct: Double = 0, time: Date? = nil, userID: Int = -1, basalKJ: Double = 0, musclePct: Double = 0,
                waterKg: Double = 0) {
        self.fatPct = fatPct; self.time = time; self.userID = userID; self.basalKJ = basalKJ
        self.musclePct = musclePct; self.waterKg = waterKg
    }
}

func round(_ v: Double, _ places: Int) -> Double {
    let p = pow(10.0, Double(places))
    return (v * p).rounded() / p
}

private let lbToKg = 0.45359237
private let unsuccessful = 0xFFFF

/// Mass: 0.005 kg (SI) or 0.01 lb (imperial).
func mass(_ raw: Int, imperial: Bool) -> Double {
    imperial ? round(Double(raw) * 0.01 * lbToKg, 3) : round(Double(raw) * 0.005, 3)
}

func heightM(_ raw: Int, imperial: Bool) -> Double {
    imperial ? round(Double(raw) * 0.1 * 0.0254, 3) : round(Double(raw) * 0.001, 3)
}

struct ByteReader {
    let b: [UInt8]
    var i = 0
    var failed = false
    init(_ b: [UInt8]) { self.b = b }

    mutating func u8() -> Int {
        guard !failed, i + 1 <= b.count else { failed = true; return 0 }
        defer { i += 1 }
        return Int(b[i])
    }

    mutating func u16() -> Int {
        guard !failed, i + 2 <= b.count else { failed = true; return 0 }
        defer { i += 2 }
        return Int(b[i]) | Int(b[i + 1]) << 8
    }

    /// Date Time (7 bytes). Year/month/day 0 = unknown → nil.
    mutating func dateTime(_ tz: TimeZone) -> Date? {
        let y = u16(), mo = u8(), d = u8(), h = u8(), mi = u8(), s = u8()
        guard !failed, y != 0, mo != 0, d != 0 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))
    }
}

func le16(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }

/// Decodes a Weight Measurement (0x2A9D). The scale sends local time without a zone; pass the zone it was set to.
public func parseWeight(_ bytes: [UInt8], timeZone tz: TimeZone) throws -> Weight {
    var r = ByteReader(bytes)
    let flags = r.u8()
    let imperial = flags & 0x01 != 0
    let raw = r.u16()
    var w = Weight()
    if flags & 0x02 != 0 { w.time = r.dateTime(tz) }
    if flags & 0x04 != 0 { w.userID = r.u8() }
    if flags & 0x08 != 0 {
        w.bmi = round(Double(r.u16()) * 0.1, 1)
        w.heightM = heightM(r.u16(), imperial: imperial)
    }
    if r.failed { throw ScaleError.short("Weight Measurement") }
    if raw == unsuccessful { throw ScaleError.unsuccessful }
    w.weightKg = mass(raw, imperial: imperial)
    return w
}

/// Decodes a Body Composition Measurement (0x2A9C). The BF 990 sends neither time nor user here:
/// take them from the Weight Measurement just before.
public func parseBody(_ bytes: [UInt8], timeZone tz: TimeZone) throws -> Body {
    var r = ByteReader(bytes)
    let flags = r.u16()
    let imperial = flags & 0x0001 != 0
    let fat = r.u16()
    var m = Body()
    m.more = flags & 0x1000 != 0
    if flags & 0x0002 != 0 { m.time = r.dateTime(tz) }
    if flags & 0x0004 != 0 { m.userID = r.u8() }
    if flags & 0x0008 != 0 { m.basalKJ = Double(r.u16()) }
    if flags & 0x0010 != 0 { m.musclePct = round(Double(r.u16()) * 0.1, 1) }
    if flags & 0x0020 != 0 { m.muscleKg = mass(r.u16(), imperial: imperial) }
    if flags & 0x0040 != 0 { m.fatFreeKg = mass(r.u16(), imperial: imperial) }
    if flags & 0x0080 != 0 { m.softLeanKg = mass(r.u16(), imperial: imperial) }
    if flags & 0x0100 != 0 { m.waterKg = mass(r.u16(), imperial: imperial) }
    if flags & 0x0200 != 0 { m.impedanceOhm = round(Double(r.u16()) * 0.1, 1) }
    if flags & 0x0400 != 0 { m.weightKg = mass(r.u16(), imperial: imperial) }
    if flags & 0x0800 != 0 { m.heightM = heightM(r.u16(), imperial: imperial) }
    if r.failed { throw ScaleError.short("Body Composition Measurement") }
    if fat == unsuccessful { throw ScaleError.unsuccessful }
    m.fatPct = round(Double(fat) * 0.1, 1)
    return m
}

/// Merges the fields of a continuation packet (flag bit 12 set on `a`) into the first one.
public func joinBody(_ a: Body, _ b: Body) -> Body {
    var a = a
    func fill(_ x: inout Double, _ y: Double) { if x == 0 { x = y } }
    fill(&a.basalKJ, b.basalKJ)
    fill(&a.musclePct, b.musclePct)
    fill(&a.muscleKg, b.muscleKg)
    fill(&a.fatFreeKg, b.fatFreeKg)
    fill(&a.softLeanKg, b.softLeanKg)
    fill(&a.waterKg, b.waterKg)
    fill(&a.impedanceOhm, b.impedanceOhm)
    fill(&a.weightKg, b.weightKg)
    fill(&a.heightM, b.heightM)
    if a.time == nil { a.time = b.time }
    a.more = b.more
    return a
}

// MARK: - User Control Point (0x2A9F)

/// Requests to the User Control Point and their responses (indications, opcode 0x20).
public enum UCP {
    static let opRegister: UInt8 = 0x01
    static let opConsent: UInt8 = 0x02
    static let opDelete: UInt8 = 0x03
    static let opResponse: UInt8 = 0x20

    /// Registers a new user slot protected by `code` (0–9999). The response carries the new slot index.
    public static func register(code: Int) -> [UInt8] { [opRegister, UInt8(code & 0xFF), UInt8(code >> 8 & 0xFF)] }
    /// Unlocks a user slot for this connection; right after a successful consent the scale sends that slot's
    /// stored measurements.
    public static func consent(index: Int, code: Int) -> [UInt8] {
        [opConsent, UInt8(index & 0xFF), UInt8(code & 0xFF), UInt8(code >> 8 & 0xFF)]
    }
    /// Deletes the user the connection currently has consent for.
    public static func delete() -> [UInt8] { [opDelete] }

    public struct Response: Equatable, Sendable {
        public var request: UInt8
        public var result: UInt8
        public var userIndex: Int  // only for a successful register

        public func check() throws {
            switch result {
            case 0x01: return
            case 0x02: throw ScaleError.ucp("opcode not supported")
            case 0x03: throw ScaleError.ucp("invalid parameter")
            case 0x04: throw ScaleError.ucp("operation failed (wrong code, unknown slot or all slots taken)")
            case 0x05: throw ScaleError.ucp("user not authorized")
            default: throw ScaleError.ucp(String(format: "result code 0x%02x", result))
            }
        }
    }

    public static func parse(_ b: [UInt8]) throws -> Response {
        guard b.count >= 3, b[0] == opResponse else {
            throw ScaleError.unexpected("unexpected User Control Point response: \(hex(b))")
        }
        var r = Response(request: b[1], result: b[2], userIndex: -1)
        if r.request == opRegister, r.result == 0x01, b.count >= 4 { r.userIndex = Int(b[3]) }
        return r
    }

    /// Checks the response to a consent request.
    public static func consentResult(_ b: [UInt8]) throws {
        let r = try parse(b)
        guard r.request == opConsent else {
            throw ScaleError.unexpected(String(format: "response to opcode 0x%02x instead of consent", r.request))
        }
        do { try r.check() } catch { throw ScaleError.ucp("consent: \(error.localizedDescription)") }
    }
}

// MARK: - User data, clock, features

public enum Encode {
    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// Date of Birth (0x2A85): year u16, month, day.
    public static func dateOfBirth(_ d: Date) -> [UInt8] {
        let c = utc.dateComponents([.year, .month, .day], from: d)
        let y = c.year ?? 0
        return [UInt8(y & 0xFF), UInt8(y >> 8 & 0xFF), UInt8(c.month ?? 0), UInt8(c.day ?? 0)]
    }

    public static func parseDateOfBirth(_ b: [UInt8]) throws -> Date? {
        guard b.count >= 4 else { throw ScaleError.short("Date of Birth") }
        let y = le16(b, 0)
        guard y != 0, b[2] != 0, b[3] != 0 else { return nil }
        return utc.date(from: DateComponents(year: y, month: Int(b[2]), day: Int(b[3])))
    }

    /// Height (0x2A8E) in cm (uint16, resolution 0.01 m).
    public static func height(cm: Int) -> [UInt8] { [UInt8(cm & 0xFF), UInt8(cm >> 8 & 0xFF)] }

    /// First Name (0x2A8A), upper case, at most 20 bytes. The BF 990 does not offer this characteristic.
    public static func firstName(_ s: String) -> [UInt8] {
        Array(s.trimmingCharacters(in: .whitespaces).uppercased().utf8.prefix(20))
    }

    /// Database Change Increment (0x2A99): after changing user data write the old value + 1.
    public static func dbIncrement(_ n: UInt32) -> [UInt8] {
        [UInt8(n & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 24 & 0xFF)]
    }

    public static func parseDBIncrement(_ b: [UInt8]) -> UInt32 {
        guard b.count >= 4 else { return 0 }
        return UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
    }

    /// Current Time (0x2A2B), adjust reason "manual time update".
    public static func currentTime(_ d: Date, timeZone tz: TimeZone) -> [UInt8] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday, .nanosecond], from: d)
        let y = c.year!
        let wd = (c.weekday! + 5) % 7 + 1  // specification: Monday = 1 … Sunday = 7
        return [UInt8(y & 0xFF), UInt8(y >> 8 & 0xFF), UInt8(c.month!), UInt8(c.day!), UInt8(c.hour!), UInt8(c.minute!),
                UInt8(c.second!), UInt8(wd), UInt8(c.nanosecond! * 256 / 1_000_000_000), 0x01]
    }

    public static func parseCurrentTime(_ b: [UInt8], timeZone tz: TimeZone) throws -> Date? {
        var r = ByteReader(b)
        let d = r.dateTime(tz)
        if r.failed { throw ScaleError.short("Current Time") }
        return d
    }

    /// Weight Scale Feature (0x2A9E) as readable names.
    public static func weightFeatures(_ b: [UInt8]) -> [String] {
        guard b.count >= 4 else { return [] }
        let f = UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
        var out: [String] = []
        if f & 1 != 0 { out.append("time stamp") }
        if f & 2 != 0 { out.append("multiple users") }
        if f & 4 != 0 { out.append("BMI") }
        if case let r = (f >> 3) & 0xF, r != 0 { out.append("weight resolution \(r)") }
        if case let r = (f >> 7) & 0x7, r != 0 { out.append("height resolution \(r)") }
        return out
    }

    static let bodyFeatureNames = ["time stamp", "multiple users", "basal metabolism", "muscle percentage",
                                   "muscle mass", "fat free mass", "soft lean mass", "body water mass", "impedance",
                                   "weight", "height"]

    /// Body Composition Feature (0x2A9B) as readable names.
    public static func bodyFeatures(_ b: [UInt8]) -> [String] {
        guard b.count >= 4 else { return [] }
        let f = UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
        return bodyFeatureNames.enumerated().filter { f & (1 << UInt32($0.offset)) != 0 }.map(\.element)
    }
}

/// "e4 01 c4 01"
public func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined(separator: " ") }

/// Parses "e4 01 c4 01" or "e401c401"; nil for anything that is not hex.
public func hexBytes(_ s: String) -> [UInt8]? {
    let digits = Array(s.replacingOccurrences(of: " ", with: ""))
    guard digits.count % 2 == 0 else { return nil }
    var out: [UInt8] = []
    out.reserveCapacity(digits.count / 2)
    var i = 0
    while i < digits.count {
        guard let v = UInt8(String(digits[i ... i + 1]), radix: 16) else { return nil }
        out.append(v)
        i += 2
    }
    return out
}
