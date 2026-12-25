import XCTest
@testable import PalStats

final class HelperLifecycleTests: XCTestCase {
    private func fixture(_ source: String, timeout: TimeInterval) throws -> SensorGroup? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PalStats-\(UUID().uuidString).sh")
        try ("#!/bin/sh\n" + source + "\n").write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return HelperLauncher.runSensors(timeout: timeout, url: url)
    }

    func testSuccessAndBoundedTimeout() throws {
        let valid = #"echo '{"ok":true,"temperatures":[{"label":"CPU","value":52,"unit":"°C"}]}'"#
        XCTAssertEqual(try fixture(valid, timeout: 1)?.cpuTemperature?.value, 52)
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertNil(try fixture("trap '' TERM\nexec /bin/sleep 3", timeout: 0.15))
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 1.5)
    }

    func testStopCancelsInFlightAndRejectsLateCacheWrite() {
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let sampler = SensorSampler(autoStart: false) { token in
            entered.signal()
            _ = release.wait(timeout: .now() + 2)
            XCTAssertTrue(token.isCancelled)
            finished.signal()
            return SensorGroup(temperatures: [.init(label: "CPU", value: 52, unit: "°C")], fans: [])
        }
        sampler.setDemand(enabled: false, lowPower: true)
        sampler.setDemand(enabled: true, lowPower: false)
        XCTAssertEqual(entered.wait(timeout: .now() + 1), .success)
        sampler.setDemand(enabled: true, lowPower: false)
        sampler.setDemand(enabled: true, lowPower: true)
        sampler.stop()
        release.signal()
        XCTAssertEqual(finished.wait(timeout: .now() + 1), .success)
        XCTAssertEqual(entered.wait(timeout: .now() + 0.06), .timedOut)
        XCTAssertTrue(sampler.sample().isEmpty)
    }
}
