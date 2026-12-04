import Foundation
import RoomPlan

/// Turns RoomPlan's CapturedRoom (or a saved room.json) into plain plan items.
enum FloorPlanItems {
    static func from(_ room: CapturedRoom) -> [PlanItem] {
        func surfaces(_ list: [CapturedRoom.Surface], _ kind: PlanItem.Kind) -> [PlanItem] {
            list.map { PlanItem(kind: kind, transform: $0.transform, dimensions: $0.dimensions, label: nil) }
        }
        return surfaces(room.walls, .wall) + surfaces(room.doors, .door) + surfaces(room.windows, .window)
            + surfaces(room.openings, .opening)
            + room.objects.map {
                PlanItem(kind: .object, transform: $0.transform, dimensions: $0.dimensions,
                         label: String(describing: $0.category))
            }
    }

    /// Reads a room.json written by RoomSaver.
    static func load(_ url: URL) throws -> FloorPlan {
        let room = try JSONDecoder().decode(CapturedRoom.self, from: Data(contentsOf: url))
        return FloorPlan(items: from(room))
    }
}
