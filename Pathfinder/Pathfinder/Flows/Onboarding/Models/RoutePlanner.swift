//
//  RoutePlanner.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics

nonisolated struct Route: Equatable {
    /// Indices into `StreetMap.nodes`, from start to destination.
    let nodes: [Int]
    /// Map coordinates of `nodes`.
    let points: [CGPoint]
    let length: CGFloat
}

nonisolated struct RoutePlanner {
    let map: StreetMap

    /// Waypoints inside `area` that have at least one street staying inside it.
    func waypoints(in area: CGRect) -> [Int] {
        map.waypoints.filter { node in
            area.contains(map.nodes[node])
                && map.neighbors[node].contains { area.contains(map.nodes[$0.node]) }
        }
    }

    /// The shortest route from `start` to a random reachable waypoint. The whole
    /// route stays inside `area`. Destinations closer than `minimumDistance`
    /// are used only when there is nothing farther away.
    func randomRoute(
        from start: Int,
        within area: CGRect,
        minimumDistance: CGFloat,
        using generator: inout some RandomNumberGenerator
    ) -> Route? {
        guard map.nodes.indices.contains(start), area.contains(map.nodes[start]) else { return nil }

        let tree = shortestPaths(from: start, within: area)
        let origin = map.nodes[start]
        let reachable = map.waypoints.filter { $0 != start && tree.distances[$0] < .infinity }
        var candidates = reachable.filter { map.nodes[$0].distance(to: origin) >= minimumDistance }
        if candidates.isEmpty {
            let farthestFirst = reachable.sorted {
                map.nodes[$0].distance(to: origin) > map.nodes[$1].distance(to: origin)
            }
            candidates = Array(farthestFirst.prefix((farthestFirst.count + 1) / 2))
        }

        guard let destination = candidates.randomElement(using: &generator) else { return nil }
        return route(to: destination, in: tree)
    }

    /// Shortest route between two nodes, using only nodes inside `area`.
    func shortestRoute(from start: Int, to destination: Int, within area: CGRect) -> Route? {
        guard map.nodes.indices.contains(start), map.nodes.indices.contains(destination),
              area.contains(map.nodes[start]) else { return nil }
        let tree = shortestPaths(from: start, within: area)
        guard tree.distances[destination] < .infinity else { return nil }
        return route(to: destination, in: tree)
    }

    private struct ShortestPathTree {
        var distances: [CGFloat]
        var previous: [Int?]
    }

    private func route(to destination: Int, in tree: ShortestPathTree) -> Route {
        var path = [destination]
        while let node = path.last, let previous = tree.previous[node] {
            path.append(previous)
        }
        path.reverse()
        return Route(nodes: path, points: path.map { map.nodes[$0] }, length: tree.distances[destination])
    }

    /// Dijkstra's algorithm with a binary heap.
    private func shortestPaths(from start: Int, within area: CGRect) -> ShortestPathTree {
        var tree = ShortestPathTree(
            distances: [CGFloat](repeating: .infinity, count: map.nodes.count),
            previous: [Int?](repeating: nil, count: map.nodes.count)
        )
        tree.distances[start] = 0
        var queue = MinimumHeap()
        queue.push(node: start, distance: 0)

        while let (node, distance) = queue.pop() {
            // Skip entries that were superseded by a shorter distance.
            guard distance <= tree.distances[node] else { continue }
            for neighbor in map.neighbors[node] where area.contains(map.nodes[neighbor.node]) {
                let candidate = distance + neighbor.length
                if candidate < tree.distances[neighbor.node] {
                    tree.distances[neighbor.node] = candidate
                    tree.previous[neighbor.node] = node
                    queue.push(node: neighbor.node, distance: candidate)
                }
            }
        }
        return tree
    }
}

private nonisolated struct MinimumHeap {
    private var entries: [(node: Int, distance: CGFloat)] = []

    mutating func push(node: Int, distance: CGFloat) {
        entries.append((node, distance))
        var child = entries.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard entries[child].distance < entries[parent].distance else { return }
            entries.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (node: Int, distance: CGFloat)? {
        guard !entries.isEmpty else { return nil }
        entries.swapAt(0, entries.count - 1)
        let smallest = entries.removeLast()
        var parent = 0
        while true {
            var candidate = parent
            for child in [2 * parent + 1, 2 * parent + 2]
            where child < entries.count && entries[child].distance < entries[candidate].distance {
                candidate = child
            }
            guard candidate != parent else { return smallest }
            entries.swapAt(parent, candidate)
            parent = candidate
        }
    }
}
