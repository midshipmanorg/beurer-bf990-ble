import Foundation

// Beurer vendor packets that the BF 990 sends after the standard records when the hand electrodes were held.
// The mapping was found by comparing captures with the values shown in Beurer's HealthManager Pro app
// (see README.md, "Beurer vendor packets").

/// FFF7: ten u16 / 10 – legs, arms, trunk; first fat %, then muscle %. Left before right fits the legs;
/// for the arms the two values were too close to tell.
public struct VendorSegments: Equatable, Sendable {
    public var fatLegL, fatLegR, fatArmL, fatArmR, fatTrunk: Double
    public var muscleLegL, muscleLegR, muscleArmL, muscleArmR, muscleTrunk: Double
}

public func parseSegments(_ b: [UInt8]) throws -> VendorSegments {
    guard b.count >= 20 else { throw ScaleError.short("FFF7") }
    func v(_ i: Int) -> Double { round(Double(le16(b, 2 * i)) * 0.1, 1) }
    return VendorSegments(fatLegL: v(0), fatLegR: v(1), fatArmL: v(2), fatArmR: v(3), fatTrunk: v(4),
                          muscleLegL: v(5), muscleLegR: v(6), muscleArmL: v(7), muscleArmR: v(8), muscleTrunk: v(9))
}

/// FFF5 (20 bytes, little endian).
public struct VendorExtra: Equatable, Sendable {
    public var visceral: Double       // bytes 3–4 / 10; the app shows "12" for 120
    public var metabolicAge: Int      // byte 5
    public var basalKJ: Double        // bytes 6–7, same as in the standard record
    public var activeKJ: Double       // bytes 8–9, basal × activity factor (1.5 at level 3)
    public var boneKg: Double         // bytes 10–11 × 0.005; soft lean mass + bone = fat-free mass
    public var fatFreeKg: Double      // bytes 12–13 × 0.005
    public var proteinKg: Double      // bytes 14–15 × 0.005
    public var muscleTotalKg: Double  // bytes 16–17 × 0.005, "muscle mass incl. organ muscle"
    public var userIndex: Int         // byte 19
    // meaning unknown
    public var byte18: Int
    public var flags: Int    // byte 0, seen as 0x0e
    public var field12: Int  // bytes 1–2, seen as 0xffff
}

public func parseExtra(_ b: [UInt8]) throws -> VendorExtra {
    guard b.count >= 20 else { throw ScaleError.short("FFF5") }
    func u(_ i: Int) -> Int { le16(b, i) }
    return VendorExtra(visceral: round(Double(u(3)) * 0.1, 1), metabolicAge: Int(b[5]), basalKJ: Double(u(6)),
                       activeKJ: Double(u(8)), boneKg: mass(u(10), imperial: false),
                       fatFreeKg: mass(u(12), imperial: false), proteinKg: mass(u(14), imperial: false),
                       muscleTotalKg: mass(u(16), imperial: false), userIndex: Int(b[19]), byte18: Int(b[18]),
                       flags: Int(b[0]), field12: u(1))
}

/// FFF8: u16 values in Ω; the first equals the impedance of the standard record, the meaning of the second
/// (another path or frequency) is unknown. Zeros are dropped.
public func parseImpedances(_ b: [UInt8]) -> [Double] {
    stride(from: 0, to: b.count - 1, by: 2).map { Double(le16(b, $0)) }.filter { $0 != 0 }
}
