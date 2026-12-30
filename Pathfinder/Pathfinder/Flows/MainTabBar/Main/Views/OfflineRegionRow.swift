//
//  OfflineRegionRow.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct OfflineRegionRow: View {
    let region: OfflineMapRegion
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                Text(region.name)
                    .foregroundStyle(.primary)
                if let size = region.sizeInBytes {
                    Text(size, format: .byteCount(style: .file))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !region.isComplete {
                    Label(String(localized: "Incomplete"), systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
        }
        // Without stored bounds there is nowhere to move the camera.
        .disabled(region.bounds == nil)
    }
}
