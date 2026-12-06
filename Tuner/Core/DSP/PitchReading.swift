//
//  PitchReading.swift
//  Tuner
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation

/// One pitch measurement: what was heard, the nearest note, and how far off.
nonisolated
struct PitchReading: Sendable, Equatable {
    let frequency: Double   // Hz, as measured
    let note: Note          // nearest note
    let cents: Double       // + sharp, - flat
}
