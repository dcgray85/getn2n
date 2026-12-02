//
//  PitchDetector.swift
//  Tuner
//
//  Created by Daniel Gray on 12/2/26.
//

import Foundation
import Accelerate

nonisolated
struct PitchDetector {
    
    let sampleRate: Double
    let windowSize: Int
    let minimumRMS: Float
    
    init(sampleRate: Double, windowSize: Int, minimumRMS: Float = 0.01) {
        precondition(windowSize > 0 && (windowSize & (windowSize - 1) == 0),
                     "windowSize must be a power of two for the FFT")
        // The power-of-two check uses a bit trick: a power of two has exactly one bit set,
        // so n & (n - 1) clears it and leaves 0. The FFT in step 3 needs this.
        
        self.sampleRate = sampleRate
        self.windowSize = windowSize
        self.minimumRMS = minimumRMS
    }
    
    func detect(_ samples: [Float]) -> Double? {
        precondition(samples.count == windowSize,
                     "Expected \(windowSize) samples, got \(samples.count)")
        guard isLoudEnough(samples) else { return nil }
        return nil  // step 3: FFT peak goes here
    }
    
    func isLoudEnough(_ samples: [Float]) -> Bool {
        vDSP.rootMeanSquare(samples) >= minimumRMS
    }
}
