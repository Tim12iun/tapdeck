import Foundation

/// Always-on memory of what was just played.
///
/// Rule: the buffer holds the current phrase. A phrase ends when nothing is played for
/// `pauseSeconds`; the next note then starts a new phrase and the old one is handed back
/// so it can be kept as an automatic take. A phrase never grows beyond `maxSeconds`
/// (the oldest notes drop out), unless a manual recording is running.
final class CaptureBuffer {
    private let lock = NSLock()
    private var spans: [NoteSpan] = []
    private var open: [Int: (start: Double, velocity: Int)] = [:]
    private var lastEventTime: Double = 0
    private var recording = false

    private var _pauseSeconds: Double = 5
    var pauseSeconds: Double {
        get { lock.lock(); defer { lock.unlock() }; return _pauseSeconds }
        set { lock.lock(); _pauseSeconds = max(1, newValue); lock.unlock() }
    }

    let maxSeconds: Double = 120

    /// Returns the previous phrase if this note starts a new one after a pause.
    func noteOn(note: Int, velocity: Int, time: Double) -> [NoteSpan]? {
        lock.lock()
        defer { lock.unlock() }

        var finished: [NoteSpan]? = nil
        let hasContent = !spans.isEmpty || !open.isEmpty
        if !recording, hasContent, time - lastEventTime > _pauseSeconds {
            finished = drain(now: lastEventTime)
        }

        if let previous = open[note] {
            spans.append(NoteSpan(start: previous.start, duration: max(0.02, time - previous.start), note: note, velocity: previous.velocity))
        }
        open[note] = (time, velocity)
        lastEventTime = time

        if !recording {
            let cutoff = time - maxSeconds
            spans.removeAll { $0.start < cutoff }
        }
        return finished
    }

    func noteOff(note: Int, time: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard let o = open.removeValue(forKey: note) else { return }
        spans.append(NoteSpan(start: o.start, duration: max(0.02, time - o.start), note: note, velocity: o.velocity))
        lastEventTime = time
    }

    /// Takes the current phrase out of the buffer (Capture).
    func flush(now: Double) -> [NoteSpan]? {
        lock.lock()
        defer { lock.unlock() }
        return drain(now: now)
    }

    /// Starts or stops a manual recording. Returns the phrase that ended with this switch, if any.
    func setRecording(_ on: Bool, now: Double) -> [NoteSpan]? {
        lock.lock()
        defer { lock.unlock() }
        let finished = drain(now: now)
        recording = on
        return finished
    }

    func stats(now: Double) -> (count: Int, seconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        let count = spans.count + open.count
        guard count > 0 else { return (0, 0) }
        let first = min(spans.map { $0.start }.min() ?? now, open.values.map { $0.start }.min() ?? now)
        let end = open.isEmpty ? lastEventTime : now
        return (count, max(0, end - first))
    }

    /// Must be called with the lock held. Returns notes sorted by time, starting at 0.
    private func drain(now: Double) -> [NoteSpan]? {
        var all = spans
        for (note, o) in open {
            all.append(NoteSpan(start: o.start, duration: max(0.05, now - o.start), note: note, velocity: o.velocity))
        }
        spans.removeAll()
        open.removeAll()
        guard !all.isEmpty else { return nil }
        all.sort { $0.start < $1.start }
        let origin = all[0].start
        for i in all.indices {
            all[i].start -= origin
        }
        return all
    }
}
