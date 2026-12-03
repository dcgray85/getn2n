//
//  SlidingWindow.swift
//  Tuner
//
//  Created by Daniel Gray on 12/2/26.
//

import Foundation

nonisolated
struct SlidingWindow {
    let windowSize: Int
    let hopSize: Int
    private var buffer: [Float] = []
    
    init(windowSize: Int, hopSize: Int) {
        // hop must be at least 1 and no bigger than the window
        precondition(hopSize >= 1 && hopSize <= windowSize,
        "hopSize must be between 1 and windowSize")
        
        self.windowSize = windowSize
        self.hopSize = hopSize
    }
    
    /// Adds new samples and returns every complete window now available, oldest first.
    ///
    /// Samples are accumulated in an internal buffer. Each time the buffer holds at
    /// least ``windowSize`` samples, a window is emitted and the buffer advances by
    /// ``hopSize`` samples, so consecutive windows overlap by `windowSize - hopSize`.
    /// Leftover samples are kept for the next call.
    ///
    /// - Parameter samples: The newly captured audio samples, in chronological order.
    ///   May be empty or any length; it need not be a multiple of ``hopSize``.
    /// - Returns: Zero or more windows, each exactly ``windowSize`` samples long,
    ///   ordered oldest first. Empty if not enough samples have accumulated yet.
    ///
    /// ```swift
    /// var window = SlidingWindow(windowSize: 4, hopSize: 2)
    /// window.append([1, 2, 3])          // []
    /// window.append([4, 5, 6])          // [[1, 2, 3, 4], [3, 4, 5, 6]]
    /// ```
    mutating func append(_ samples: [Float]) -> [[Float]] {
        buffer.append(contentsOf: samples)
        
        var windows: [[Float]] = []
        
        while buffer.count >= windowSize {
            windows.append(Array(buffer.prefix(windowSize)))
            buffer.removeFirst(hopSize)
        }
        return windows
    }
}
