import AppKit
import Darwin
import QuartzCore

/// Incremented by `draw(_:)`; benchmark.sh adds the counter to both versions.
/// It shows that the old 30 Hz redraw really runs without a visible window.
var benchmarkDraws = 0

/// Measures the pet view alone. The window is never ordered in, awareness is
/// never started, and no preference is read or written.
@main
enum RenderBenchmark {
    static func usage() -> rusage {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return usage
    }

    static func cpuSeconds() -> Double {
        let now = usage()
        return Double(now.ru_utime.tv_sec + now.ru_stime.tv_sec)
            + Double(now.ru_utime.tv_usec + now.ru_stime.tv_usec) / 1_000_000
    }

    static func makeView(frame: NSRect, image: NSImage, visible: Bool) -> PetView {
        #if BASELINE
        return PetView(frame: frame, image: image)
        #else
        return PetView(frame: frame, image: image, environment: PetEnvironment(
            isVisible: { _ in visible }, reducesMotion: { false }, isLowPower: { false }
        ))
        #endif
    }

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3, let image = NSImage(contentsOfFile: arguments[1]) else {
            fputs("Usage: RenderBenchmark <pet.png> companion|coding|party|hidden [seconds]\n", stderr)
            exit(64)
        }
        let scenario = arguments[2]
        let duration = arguments.count > 3 ? Double(arguments[3]) ?? 6 : 6
        let application = NSApplication.shared
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 237, height: 318),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        let view = makeView(
            frame: NSRect(origin: .zero, size: panel.frame.size),
            image: image, visible: scenario != "hidden"
        )
        panel.contentView = view
        view.setScene(scenario == "coding" ? .coding : .companion)
        let workload = scenario == "party"
            ? Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                view.party()
                view.showMessage("快乐加载到 100%！", duration: 2)
            }
            : nil

        // One second of warm-up keeps launch work out of the sample.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in
            let (startCPU, startDraws) = (cpuSeconds(), benchmarkDraws)
            let startWall = ProcessInfo.processInfo.systemUptime
            Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { _ in
                let elapsed = ProcessInfo.processInfo.systemUptime - startWall
                let consumed = cpuSeconds() - startCPU
                let result: [String: Any] = [
                    "scenario": scenario,
                    "seconds": elapsed,
                    "cpu_percent_one_core": consumed / elapsed * 100,
                    "draws_per_second": Double(benchmarkDraws - startDraws) / elapsed,
                    "peak_resident_mib": Double(usage().ru_maxrss) / 1_048_576,
                    "animations": animationCount(view.layer),
                    "window_visible": panel.isVisible
                ]
                let data = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
                print(String(decoding: data, as: UTF8.self))
                workload?.invalidate()
                exit(0)
            }
        }
        application.run()
    }

    static func animationCount(_ layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        return (layer.animationKeys()?.count ?? 0)
            + (layer.sublayers ?? []).reduce(0) { $0 + animationCount($1) }
    }
}
