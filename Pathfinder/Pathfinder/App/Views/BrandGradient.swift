//
//  BrandGradient.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

extension ShapeStyle where Self == LinearGradient {
    /// The brand color: light at the top, dark at the bottom.
    static var brand: LinearGradient {
        LinearGradient(colors: [Color(.brandLight), Color(.brandDark)], startPoint: .top, endPoint: .bottom)
    }
}
