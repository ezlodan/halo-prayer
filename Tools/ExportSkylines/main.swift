// ExportSkylines <folder>: writes every city's skyline, exactly as the open notch draws it, as
// SVG path data for the website (site/skylines/<id>.json, plus cities.json). Touches no settings.
import Foundation
import SwiftUI

/// Scene geometry of the open notch: Landscape is the scene's width plus 40, and its ground sits
/// 2 pt under the 62 pt of headroom (see SceneGround).
let width: CGFloat = 448, ground: CGFloat = 64
/// One fixed day, so the site's skylines don't change between exports.
let seed: UInt64 = 20_436

func svg(_ p: Path) -> String {
    func n(_ v: CGFloat) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", Double(r))
    }
    var s = ""
    p.forEach { e in
        switch e {
        case .move(let a): s += "M\(n(a.x)) \(n(a.y))"
        case .line(let a): s += "L\(n(a.x)) \(n(a.y))"
        case .quadCurve(let a, let c): s += "Q\(n(c.x)) \(n(c.y)) \(n(a.x)) \(n(a.y))"
        case .curve(let a, let c1, let c2): s += "C\(n(c1.x)) \(n(c1.y)) \(n(c2.x)) \(n(c2.y)) \(n(a.x)) \(n(a.y))"
        case .closeSubpath: s += "Z"
        }
    }
    return s
}

func rects(_ rs: [CGRect]) -> [[Double]] {
    rs.map { [$0.minX, $0.minY, $0.width, $0.height].map { (Double($0) * 10).rounded() / 10 } }
}

func layers(_ city: City?) -> [String: Any] {
    let l = SkylineCache.layers(seed: seed, city: city, width: width, ground: ground)
    return [
        "hills": svg(l.hills),
        "far": svg(l.far.path), "farBodies": rects(l.far.bodies),
        "mid": svg(l.mid.path), "midBodies": rects(l.mid.bodies),
        "water": l.mid.water.map { [Double($0.lowerBound), Double($0.upperBound)] },
        "near": svg(l.near.path),
    ]
}

let folder = CommandLine.arguments.dropFirst().first ?? "site/skylines"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
func write(_ object: Any, _ name: String) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
}

var list: [[String: Any]] = []
for c in City.all {
    try write(layers(c), "\(c.id).json")
    list.append(["id": c.id, "name": c.name, "region": c.region.rawValue, "lat": c.lat, "lon": c.lon])
}
try write(layers(nil), "elsewhere.json")
try write(["width": width, "ground": ground, "cities": list] as [String: Any], "cities.json")
print("Wrote \(list.count + 1) skylines to \(folder)")
