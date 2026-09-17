import Foundation
import Testing
@testable import WTCore

struct DeviceIdentityTests {
    let database = TemporaryDatabase()

    @Test func seqContinuesAfterReopen() throws {
        do {
            let store = try database.open()
            let seqs = try store.db.write { db in
                try [DeviceIdentity.nextSeq(in: db), DeviceIdentity.nextSeq(in: db)]
            }
            #expect(seqs == [1, 2])
        }
        let store = try database.open()
        let seq = try store.db.write { db in try DeviceIdentity.nextSeq(in: db) }
        #expect(seq == 3)
    }

    @Test func deviceIDIsStableAcrossReopen() throws {
        let first = try database.open().deviceID
        let second = try database.open().deviceID
        #expect(first == second)
        #expect(first.hasPrefix("watch:"))
        #expect(first == first.lowercased())
        #expect(UUID(uuidString: String(first.dropFirst("watch:".count))) != nil)
    }

    @Test func deviceKindPrefixesDeviceID() throws {
        #expect(try database.open(deviceKind: "phone").deviceID.hasPrefix("phone:"))
    }
}
