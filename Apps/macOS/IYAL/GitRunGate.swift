// One `git status` at a time for the sidebar marks (GITMARK follow-up, Vignesh). A running read cannot be stopped
// (cancelling a task does not stop the program), so a new request while one runs is remembered and runs once when
// the first has ended. Pure state; the model owns the tasks.
import Foundation

struct GitRunGate: Equatable, Sendable {
    private(set) var running = false
    private var again = false

    /// A new read is wanted. True: start it now. False: one is running; it will be asked again when it ends.
    mutating func request() -> Bool {
        if running { again = true; return false }
        running = true
        return true
    }

    /// The running read has ended. True: another was wanted meanwhile, run it now (the gate stays busy).
    mutating func finished() -> Bool {
        if again { again = false; return true }
        running = false
        return false
    }
}
