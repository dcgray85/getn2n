//
//  SlidingWindowTests.swift
//  TunerTests
//
//  Tiny sizes and "ramp" samples (0, 1, 2, 3, ...) make it easy to see
//  exactly which samples ended up in which window.
//

import Testing
@testable import Tuner

/// Samples whose values are their own positions: 0, 1, 2, ... so a window's
/// first value tells you where it started.
private func ramp(_ range: Range<Int>) -> [Float] {
    range.map(Float.init)
}

struct SlidingWindowTests {

    @Test("No window until a full window's worth of samples has arrived")
    func notEnoughYet() {
        var sliding = SlidingWindow(windowSize: 8, hopSize: 2)

        var windows = sliding.append(ramp(0..<5))
        #expect(windows.isEmpty)
        
        windows = sliding.append(ramp(5..<7))
        #expect(windows.isEmpty)
    }

    @Test("Exactly one window's worth produces that window")
    func exactlyOneWindow() {
        var sliding = SlidingWindow(windowSize: 8, hopSize: 2)

        let windows = sliding.append(ramp(0..<8))

        #expect(windows == [ramp(0..<8)])
    }

    @Test("Each hop's worth of new samples slides the window forward by one hop")
    func slidesByHop() {
        var sliding = SlidingWindow(windowSize: 8, hopSize: 2)
        var windows = sliding.append(ramp(0..<8))  // [0...7]
        #expect(windows == [ramp(0..<8)])
        
        windows = sliding.append([8, 9])
        #expect(windows == [ramp(2..<10)])      // dropped 0,1 (sent previously)
        
        windows = sliding.append([10, 11])
        #expect(windows == [ramp(4..<12)])      // dropped 2,3 (sent previously)
    }

    @Test("Less than a hop of new samples produces nothing yet")
    func partialHop() {
        var sliding = SlidingWindow(windowSize: 8, hopSize: 2)
        var windows = sliding.append(ramp(0..<8))
        #expect(windows == [ramp(0..<8)])
        
        windows = sliding.append([8])
        #expect(windows.isEmpty)    // only 1 of 2.  buffer length is now 7, so no window returned.
        
        windows = sliding.append([9])
        #expect(windows == [ramp(2..<10)]) // now a full hop. Buffer is 8, The window is returned.
    }

    @Test("One big chunk can complete several windows at once, oldest first")
    func severalWindowsFromOneChunk() {
        var sliding = SlidingWindow(windowSize: 8, hopSize: 2)

        let windows = sliding.append(ramp(0..<12))

        // three windows were returned, each with the hop removed from the front.
        #expect(windows == [ramp(0..<8), ramp(2..<10), ramp(4..<12)])
    }

    @Test("A hop equal to the window size means no overlap")
    func noOverlap() {
        var sliding = SlidingWindow(windowSize: 4, hopSize: 4)

        let windows = sliding.append(ramp(0..<12))

        #expect(windows == [ramp(0..<4), ramp(4..<8), ramp(8..<12)])
    }

    /// The real microphone delivers chunks of unpredictable size. Whatever the
    /// chunk size, the windows must come out the same as if all the samples
    /// had arrived at once.
    @Test("Chunk size doesn't change the windows", arguments: [1, 3, 7, 16, 64])
    func chunkSizeDoesNotMatter(_ chunkSize: Int) {
        let total = 64
        let windowSize = 16
        let hopSize = 4

        // Expected: windows starting at 0, 4, 8, ... while a full window fits.
        let expected = stride(from: 0, through: total - windowSize, by: hopSize)
            .map { ramp($0..<($0 + windowSize)) }

        var sliding = SlidingWindow(windowSize: windowSize, hopSize: hopSize)
        var windows: [[Float]] = []
        for start in stride(from: 0, to: total, by: chunkSize) {
            windows += sliding.append(ramp(start..<min(start + chunkSize, total)))
        }

        #expect(windows == expected)
    }

    @Test("Realistic sizes: 16,384 window, 2,048 hop, 4,800-sample chunks")
    func realisticSizes() {
        var sliding = SlidingWindow(windowSize: 16_384, hopSize: 2_048)
        var windows: [[Float]] = []

        // One second of audio at 48 kHz in ten 0.1-second chunks.
        for chunk in 0..<10 {
            windows += sliding.append(ramp((chunk * 4_800)..<((chunk + 1) * 4_800)))
        }

        // First window after 16,384 samples, then one per 2,048:
        // (48,000 − 16,384) / 2,048 = 15.4, so 15 more after the first.
        #expect(windows.count == 16)
        #expect(windows.allSatisfy { $0.count == 16_384 })
        #expect(windows.last?.first == Float(15 * 2_048))   // 16th window starts at 30,720
    }
}
