import Foundation
import Testing
@testable import BF990Protocol

let berlin = TimeZone(identifier: "Europe/Berlin")!
let utc = TimeZone(identifier: "UTC")!

func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0, tz: TimeZone = utc) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = tz
    return c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}

@Suite struct StandardRecords {
    @Test func weightFull() throws {
        // flags 0x0E: SI, time, user, BMI+height; 82.35 kg; 2026-11-08 07:15:30; user 1; BMI 24.6; 1.830 m
        let w = try parseWeight([0x0E, 0x56, 0x40, 0xEA, 0x07, 11, 8, 7, 15, 30, 0x01, 0xF6, 0x00, 0x26, 0x07],
                                timeZone: berlin)
        #expect(w.weightKg == 82.35 && w.userID == 1 && w.bmi == 24.6 && w.heightM == 1.83)
        #expect(w.time == date(2026, 11, 8, 7, 15, 30, tz: berlin))
    }

    @Test func weightMinimalImperial() throws {
        let w = try parseWeight([0x01, 0xE6, 0x46], timeZone: berlin)
        #expect(w.weightKg == 82.327 && w.time == nil && w.userID == -1)
    }

    @Test func weightUnsuccessfulAndShort() {
        #expect(throws: ScaleError.unsuccessful) { try parseWeight([0x00, 0xFF, 0xFF], timeZone: berlin) }
        #expect(throws: ScaleError.self) { try parseWeight([0x02, 0x56, 0x40, 0xEA], timeZone: berlin) }
    }

    @Test func body() throws {
        let m = try parseBody([0x1E, 0x07, 0xC3, 0x00, 0xEA, 0x07, 11, 8, 7, 15, 30, 0x01, 0x9C, 0x1D, 0xA4, 0x01,
                               0x2C, 0x26, 0x46, 0x13, 0x56, 0x40], timeZone: berlin)
        #expect(m.fatPct == 19.5 && m.userID == 1 && m.basalKJ == 7580 && m.musclePct == 42)
        #expect(m.waterKg == 48.86 && m.impedanceOhm == 493.4 && m.weightKg == 82.35 && !m.more)
    }

    @Test func bodyMultiPacket() throws {
        let first = try parseBody([0x08, 0x10, 0xC3, 0x00, 0x9C, 0x1D], timeZone: berlin)
        #expect(first.more && first.fatPct == 19.5 && first.basalKJ == 7580)
        let second = try parseBody([0x00, 0x01, 0xC3, 0x00, 0x2C, 0x26], timeZone: berlin)
        let m = joinBody(first, second)
        #expect(!m.more && m.basalKJ == 7580 && m.waterKg == 48.86)
    }
}

/// A weighing with hand electrodes as the BF 990 sends it: 2A9D, 2A9C, FFF5, FFF7, FFF8 within about 2 s.
/// The packet layout is taken from real captures; the values are made up (78.4 kg, 1.76 m, user slot 1).
@Suite struct ExampleWeighing {
    @Test func standardRecords() throws {
        let w = try parseWeight(hexBytes("0e 40 3d ea 07 03 0e 08 0c 05 01 fd 00 e0 06")!, timeZone: berlin)
        #expect(w.weightKg == 78.4 && w.userID == 1 && w.bmi == 25.3 && w.heightM == 1.76)
        #expect(w.time == date(2026, 3, 14, 8, 12, 5, tz: berlin))
        // flags 0x0398: basal, muscle %, soft lean, water, impedance – no time, no user
        let b = try parseBody(hexBytes("98 03 e0 00 d0 1b 85 01 3c 2d 74 22 03 14")!, timeZone: berlin)
        #expect(b.fatPct == 22.4 && b.basalKJ == 7120 && b.musclePct == 38.9 && b.softLeanKg == 57.9)
        #expect(b.waterKg == 44.1 && b.impedanceOhm == 512.3 && b.time == nil && b.userID == -1)
    }

    @Test func vendorPackets() throws {
        let x = try parseExtra(hexBytes("0e ff ff 5a 00 29 d0 1b b8 29 44 02 80 2f 78 0a 68 1f 05 01")!)
        #expect(x.visceral == 9 && x.metabolicAge == 41 && x.basalKJ == 7120 && x.activeKJ == 10680)
        #expect(x.boneKg == 2.9 && x.fatFreeKg == 60.8 && x.proteinKg == 13.4 && x.muscleTotalKg == 40.2)
        #expect(x.userIndex == 1 && x.flags == 0x0e && x.field12 == 0xffff)
        // soft lean mass (2A9C) + bone (FFF5) = fat-free mass (FFF5)
        #expect(abs(57.9 + x.boneKg - x.fatFreeKg) < 0.05)

        let s = try parseSegments(hexBytes("da 00 dd 00 c4 00 c7 00 ed 00 60 01 5e 01 c0 01 bd 01 71 01")!)
        #expect(s.fatLegL == 21.8 && s.fatLegR == 22.1 && s.fatArmL == 19.6 && s.fatArmR == 19.9 && s.fatTrunk == 23.7)
        #expect(s.muscleLegL == 35.2 && s.muscleLegR == 35 && s.muscleArmL == 44.8 && s.muscleArmR == 44.5)
        #expect(s.muscleTrunk == 36.9)

        #expect(parseImpedances(hexBytes("00 02 d7 01 00 00")!) == [512, 471])
        #expect(throws: ScaleError.self) { try parseExtra([0x0e]) }
    }
}

@Suite struct ControlPointAndUserData {
    @Test func ucp() throws {
        #expect(UCP.consent(index: 1, code: 1234) == [0x02, 0x01, 0xD2, 0x04])
        #expect(UCP.register(code: 1234) == [0x01, 0xD2, 0x04])
        try UCP.consentResult([0x20, 0x02, 0x01])
        #expect(throws: ScaleError.self) { try UCP.consentResult([0x20, 0x02, 0x04]) }
        #expect(throws: ScaleError.self) { try UCP.consentResult([0x20, 0x01, 0x01]) }
        let r = try UCP.parse([0x20, 0x01, 0x01, 0x03])
        try r.check()
        #expect(r.userIndex == 3)
    }

    @Test func profileEncoding() throws {
        let b = Encode.dateOfBirth(date(1980, 5, 1))
        #expect(b == [0xBC, 0x07, 5, 1])
        #expect(try Encode.parseDateOfBirth(b) == date(1980, 5, 1))
        #expect(Encode.height(cm: 183) == [183, 0])
        #expect(Encode.dbIncrement(5)[0] == 5 && Encode.parseDBIncrement(Encode.dbIncrement(70000)) == 70000)
        #expect(Encode.firstName(" ann ") == Array("ANN".utf8))
    }

    @Test func currentTimeRoundTrip() throws {
        let t = date(2026, 11, 8, 7, 15, 30)  // a Sunday
        let b = Encode.currentTime(t, timeZone: utc)
        #expect(b.count == 10 && b[7] == 7)
        #expect(try Encode.parseCurrentTime(b, timeZone: utc) == t)
        #expect(Encode.currentTime(date(2026, 11, 9), timeZone: utc)[7] == 1)
    }

    @Test func features() {
        #expect(Encode.bodyFeatures([0x01 | 0x04 | 0x80, 0x01, 0, 0]).count == 4)
        // what the BF 990 reports in 0x2A9E and 0x2A9B
        #expect(Encode.weightFeatures(hexBytes("9f 00 00 00")!) == ["time stamp", "multiple users", "BMI", "weight resolution 3", "height resolution 1"])
        // note: the impedance bit is not set although the scale sends the impedance in 0x2A9C
        #expect(Encode.bodyFeatures(hexBytes("cf 10 00 00")!) == ["time stamp", "multiple users", "basal metabolism",
                                                                  "muscle percentage", "soft lean mass", "body water mass"])
    }

    @Test func hexHelpers() {
        #expect(hex([0xe4, 0x01]) == "e4 01")
        #expect(hexBytes("e401c401") == [0xe4, 0x01, 0xc4, 0x01] && hexBytes("zz") == nil && hexBytes("e") == nil)
    }
}
