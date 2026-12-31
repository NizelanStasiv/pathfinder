//
//  CGSize+WideWindow.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import CoreGraphics

nonisolated extension CGSize {
    /// A container with room for content side by side, such as an unfolded
    /// phone. A portrait iPad is as wide, but reads better in one column.
    var isWideWindow: Bool {
        width >= 700 && width > height
    }
}
