// What plays next (ADR 0022). Pure rules, no player: the app asks for the next
// track and plays it.
//
// - In order: the tracks as sorted, then round again if looping.
// - Shuffled: every track once, in a random order, before any track is played a
//   second time; then a new random round (the first of the new round is never the
//   track that just played, unless it is the only one).
//
// Swift note: the random number generator is passed in (`using:`), so a test can
// give a fixed one and always get the same order. The app uses the system's.

import Foundation

public struct MusicQueue: Equatable, Sendable {
    /// All tracks, sorted.
    public private(set) var tracks: [Track]
    /// The play order of the current round: ids, sorted or shuffled.
    public private(set) var order: [String]
    /// How many of `order` have been played, the current one included.
    public private(set) var playedCount: Int
    /// The track that is playing now (or was last), if any. It may have left `tracks` since (its file was
    /// deleted while it played); the player keeps playing it, and the queue carries on from `order`.
    public private(set) var currentID: String?
    public private(set) var shuffle: Bool
    /// Starts again after the last track (on by default; the app has no switch for it).
    public var loop: Bool

    public init<G: RandomNumberGenerator>(tracks: [Track], shuffle: Bool, loop: Bool = true, current: String? = nil, using generator: inout G) {
        self.tracks = tracks
        self.shuffle = shuffle
        self.loop = loop
        order = shuffle ? tracks.map(\.id).shuffled(using: &generator) : tracks.map(\.id)
        playedCount = 0
        currentID = nil
        if let current, tracks.contains(where: { $0.id == current }) { select(current, using: &generator) }
    }

    public init(tracks: [Track] = [], shuffle: Bool = false, loop: Bool = true, current: String? = nil) {
        var generator = SystemRandomNumberGenerator()
        self.init(tracks: tracks, shuffle: shuffle, loop: loop, current: current, using: &generator)
    }

    /// The track playing now, if it is still in the library.
    public var current: Track? { currentID.flatMap { id in tracks.first { $0.id == id } } }

    // MARK: Moving

    /// Makes `id` the current track (the person chose it, or it is the last one remembered). It counts as played
    /// first in a shuffled round. Returns false if there is no such track.
    @discardableResult
    public mutating func select<G: RandomNumberGenerator>(_ id: String, using generator: inout G) -> Bool {
        guard tracks.contains(where: { $0.id == id }) else { return false }
        currentID = id
        if shuffle {
            order = [id] + tracks.map(\.id).filter { $0 != id }.shuffled(using: &generator)
            playedCount = 1
        } else {
            order = tracks.map(\.id)
            playedCount = (order.firstIndex(of: id) ?? 0) + 1
        }
        return true
    }

    @discardableResult
    public mutating func select(_ id: String) -> Bool {
        var generator = SystemRandomNumberGenerator()
        return select(id, using: &generator)
    }

    /// The next track, made current. At the end of the round: a new round if looping, otherwise nil (and nothing
    /// changes). Nil also when there are no tracks. With nothing played yet it is the first of the round.
    public mutating func next<G: RandomNumberGenerator>(using generator: inout G) -> Track? {
        guard !tracks.isEmpty else { return nil }
        if playedCount >= order.count {
            guard loop else { return nil }
            newRound(using: &generator)
        }
        // `order` can hold ids of tracks that are gone; skip them.
        while playedCount < order.count {
            let id = order[playedCount]
            playedCount += 1
            if let track = tracks.first(where: { $0.id == id }) {
                currentID = id
                return track
            }
        }
        // Everything left in the round was gone: start again if allowed.
        guard loop else { return nil }
        newRound(using: &generator)
        return next(using: &generator)
    }

    public mutating func next() -> Track? {
        var generator = SystemRandomNumberGenerator()
        return next(using: &generator)
    }

    private mutating func newRound<G: RandomNumberGenerator>(using generator: inout G) {
        playedCount = 0
        if shuffle {
            order = tracks.map(\.id).shuffled(using: &generator)
            // Not the same track twice in a row across the round line.
            if order.count > 1, order[0] == currentID { order.swapAt(0, Int.random(in: 1..<order.count, using: &generator)) }
        } else {
            order = tracks.map(\.id)
        }
    }

    // MARK: Changing the rules or the library

    /// Shuffle on or off. The current track stays the current one; what has been played this round stays played.
    public mutating func setShuffle<G: RandomNumberGenerator>(_ on: Bool, using generator: inout G) {
        guard on != shuffle else { return }
        shuffle = on
        let present = Set(tracks.map(\.id))
        if on, let id = currentID, present.contains(id) {
            // What was played this round stays played: shuffle only what is still to come.
            let played = Array(order.prefix(playedCount)).filter { $0 != id && present.contains($0) }
            let playedSet = Set(played + [id])
            let rest = tracks.map(\.id).filter { !playedSet.contains($0) }.shuffled(using: &generator)
            order = played + [id] + rest
            playedCount = played.count + 1
            return
        }
        if let id = currentID, select(id, using: &generator) { return }
        // No current track (or it left the library): a fresh round.
        playedCount = 0
        order = on ? tracks.map(\.id).shuffled(using: &generator) : tracks.map(\.id)
    }

    public mutating func setShuffle(_ on: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffle(on, using: &generator)
    }

    /// The library changed (a rescan). The current track and what was already played this round stay as they are;
    /// tracks that arrived join the part of the round still to come (shuffled in); tracks that left are dropped.
    public mutating func update<G: RandomNumberGenerator>(tracks new: [Track], using generator: inout G) {
        let present = Set(new.map(\.id))
        let known = Set(order)
        tracks = new
        if !shuffle {
            let before = order.prefix(playedCount)
            order = new.map(\.id)
            if let id = currentID, let index = order.firstIndex(of: id) {
                playedCount = index + 1
            } else if let last = before.last(where: { present.contains($0) }), let index = order.firstIndex(of: last) {
                // The current track left: carry on after the last one still present that was played.
                playedCount = index + 1
            } else {
                playedCount = 0
            }
            return
        }
        let played = order.prefix(playedCount).filter { present.contains($0) }
        let still = order.dropFirst(playedCount).filter { present.contains($0) }
        let arrived = new.map(\.id).filter { !known.contains($0) }
        order = played + (still + arrived).shuffled(using: &generator)
        playedCount = played.count
    }

    public mutating func update(tracks new: [Track]) {
        var generator = SystemRandomNumberGenerator()
        update(tracks: new, using: &generator)
    }
}
