import Foundation

/// Simulateur de test seulement (argument prisme.debug.fige) : si le fil principal ne répond plus pendant 6 s, écrit dans
/// Documents/fige.txt ce que fait chaque fil, pour trouver la ligne qui bloque. Absent de l'appli installée.
#if targetEnvironment(simulator)
import Darwin

private typealias TraceFn = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer?>, Int32) -> Int32
private typealias TraceOutFn = @convention(c) (UnsafeMutablePointer<UnsafeMutableRawPointer?>, Int32, Int32) -> Void
private var freezeFd: Int32 = -1
private var freezeBeat = Date()
private var freezeTrace: TraceFn?
private var freezeTraceOut: TraceOutFn?
private let freezeBuf = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 80)

enum FreezeWatch {
    static func start() {
        guard Debug.arg("prisme.debug.fige") != nil, freezeFd < 0,
              let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        freezeFd = open(d.appendingPathComponent("fige.txt").path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        let any = UnsafeMutableRawPointer(bitPattern: -2)      // RTLD_DEFAULT
        if let p = dlsym(any, "backtrace") { freezeTrace = unsafeBitCast(p, to: TraceFn.self) }
        if let p = dlsym(any, "backtrace_symbols_fd") { freezeTraceOut = unsafeBitCast(p, to: TraceOutFn.self) }
        freezeBuf.initialize(repeating: nil, count: 80)
        signal(SIGUSR2) { _ in
            guard let t = freezeTrace, let o = freezeTraceOut else { return }
            o(freezeBuf, t(freezeBuf, 80), freezeFd)
        }
        say("=== lancement \(Date())\n")
        let th = Thread {
            var told = false
            while true {
                DispatchQueue.main.async { freezeBeat = Date() }
                Thread.sleep(forTimeInterval: 1)
                let late = Date().timeIntervalSince(freezeBeat)
                if late > 6, !told { told = true; dump(late) }
                if late < 3, told { told = false; say("--- fil principal de nouveau actif \(Date())\n") }
            }
        }
        th.name = "prisme.fige"; th.qualityOfService = .userInteractive; th.start()
    }

    private static func say(_ s: String) { let b = Array(s.utf8); _ = write(freezeFd, b, b.count) }

    private static func dump(_ late: TimeInterval) {
        say("### FIGÉ depuis \(Int(late)) s · \(Date())\n")
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return }
        let me = mach_thread_self()
        for i in 0..<Int(count) where list[i] != me {
            guard let p = pthread_from_mach_thread_np(list[i]) else { continue }
            var name = [CChar](repeating: 0, count: 64)
            pthread_getname_np(p, &name, 64)
            say("[fil \(i)] \(String(cString: name))\n")
            pthread_kill(p, SIGUSR2)
            usleep(60_000)
        }
        say("### fin du relevé\n")
    }
}
#else
enum FreezeWatch { static func start() {} }
#endif
