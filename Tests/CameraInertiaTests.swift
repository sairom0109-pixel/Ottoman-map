import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct CameraInertiaTests {
    private func flung(_ perFrame: CGVector, frames: Int = 6, pause: Double = 0.005) -> CameraInertia {
        var inertia = CameraInertia()
        for frame in 0...frames { inertia.track(delta: perFrame, at: Double(frame) / 60) }
        inertia.release(at: Double(frames) / 60 + pause, screenScale: 1)
        return inertia
    }

    @Test func releaseKeepsTheDragVelocityAndDirection() {
        let inertia = flung(CGVector(dx: 10, dy: -5))
        #expect(abs(inertia.velocity.dx - 600) < 1 && abs(inertia.velocity.dy + 300) < 1)
        #expect(inertia.isCoasting)
    }

    @Test func holdingStillBeforeReleaseGivesNoInertia() {
        #expect(!flung(CGVector(dx: 10, dy: 0), pause: 0.2).isCoasting)
        #expect(!flung(CGVector(dx: 0.05, dy: 0)).isCoasting)
    }

    @Test func frictionDecaysExponentiallyAndStops() {
        var inertia = flung(CGVector(dx: 10, dy: 0))
        let start = inertia.velocity.dx
        _ = inertia.step(0.08, screenScale: 1)
        let expected = start * exp(-inertia.settings.friction * 0.08)
        #expect(abs(inertia.velocity.dx - expected) < 0.01)
        var travelled = 0.0
        var frames = 0
        while inertia.isCoasting && frames < 1_000 {
            travelled += inertia.step(1.0 / 60, screenScale: 1).dx
            frames += 1
        }
        #expect(!inertia.isCoasting && frames < 200)
        #expect(travelled > 0)
    }

    @Test func distanceDoesNotDependOnFrameRate() {
        func distance(fps: Double) -> Double {
            var inertia = flung(CGVector(dx: 10, dy: 0))
            var total = 0.0
            for _ in 0..<Int(fps * 3) { total += inertia.step(1 / fps, screenScale: 1).dx }
            return total
        }
        let slow = distance(fps: 30), fast = distance(fps: 144)
        #expect(abs(slow - fast) / fast < 0.03)
    }

    @Test func interruptionAndEdgesStopTheCoast() {
        var inertia = flung(CGVector(dx: 10, dy: 10))
        inertia.blocked(x: true, y: false)
        #expect(inertia.velocity.dx == 0 && inertia.velocity.dy > 0)
        inertia.stop()
        #expect(!inertia.isCoasting)
        var wild = flung(CGVector(dx: 5_000, dy: 0))
        #expect(wild.velocity.dx <= wild.settings.maximumSpeed + 0.001)
        wild.stop()
    }

    @Test func sceneCoastsAfterAFlingAndSettles() {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        scene.baselineCamera(center: .zero, scale: 0.05)
        let start = scene.baselineCameraPosition()
        scene.baselineFling(CGVector(dx: 8, dy: 0))
        var time = 100.0
        scene.update(time)
        var previous = start
        var steps: [CGFloat] = []
        for _ in 0..<180 {
            time += 1.0 / 60
            scene.update(time)
            let now = scene.baselineCameraPosition()
            steps.append(now.x - previous.x)
            previous = now
        }
        #expect(previous.x > start.x)
        #expect(steps.first ?? 0 > steps[30])
        #expect(steps.last == 0)
        #expect(!scene.cameraInertia.isCoasting)
    }
}
