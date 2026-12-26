import Darwin
import Testing
@testable import RouterMonitor

@Test func processIdentityIsScopedToOneLifetime() throws {
    let first = try #require(Birth.read(getpid()))
    #expect(Birth.read(getpid()) == first)
    #expect(first != Birth(pid: first.pid, seconds: first.seconds + 1, micros: first.micros))
    #expect(Birth.read(0) == nil)
    #expect(!Birth(pid: first.pid, seconds: 1, micros: 1_000_000).valid)
}
