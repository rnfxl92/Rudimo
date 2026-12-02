/// The tempo and the lead last asked of the sequencer, to tell what it changes by itself (a tempo
/// ramp, a routine step, auto-flip) from the echo of a request.
///
/// A request reaches the sound a bar later: the next bar is generated a moment before it is heard,
/// with what was asked for until then. So a bar can play a value that a newer request has already
/// replaced. Every request gets a number and every bar carries the newest numbers it was generated
/// after (`BarInfo.tempoRevision`, `.leadRevision`). Only a bar made after the newest request shows
/// what the sequencer did with it.
struct RequestedSettings: Sendable {
    private var bpm: Double
    private var flipped: Bool
    private var tempoRevision = 0
    private var leadRevision = 0

    /// `bpm` and `flipped` are what the sequencer plays before anything is asked of it.
    init(bpm: Double, flipped: Bool) {
        self.bpm = bpm
        self.flipped = flipped
    }

    /// Notes a tempo request and returns its number, for the command that carries it.
    mutating func ask(bpm: Double) -> Int {
        self.bpm = bpm
        tempoRevision += 1
        return tempoRevision
    }

    /// Notes a lead request and returns its number, for the command that carries it.
    mutating func ask(flipped: Bool) -> Int {
        self.flipped = flipped
        leadRevision += 1
        return leadRevision
    }

    /// The tempo and the lead the sequencer has changed by itself as of the bar heard in `snapshot`;
    /// nil for a setting that is still as it was asked for. Each change is reported once: from then
    /// on it counts as what the sequencer was asked for.
    mutating func changes(heardIn snapshot: PlaybackSnapshot) -> (bpm: Double?, flipped: Bool?) {
        // The count-in only announces what the run starts with.
        guard let bar = snapshot.bar, !bar.isCountIn else { return (nil, nil) }
        var changes: (bpm: Double?, flipped: Bool?) = (nil, nil)
        if bar.tempoRevision == tempoRevision, bar.bpm != bpm {
            bpm = bar.bpm
            changes.bpm = bar.bpm
        }
        if bar.leadRevision == leadRevision, bar.flipped != flipped {
            flipped = bar.flipped
            changes.flipped = bar.flipped
        }
        return changes
    }
}
