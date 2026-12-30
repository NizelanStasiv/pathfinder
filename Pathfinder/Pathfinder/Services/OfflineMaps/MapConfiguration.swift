//
//  MapConfiguration.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import MapboxMaps

nonisolated enum MapConfiguration {
    /// The map and the offline downloads must use the same style.
    static var styleURI: StyleURI { .standard }

    /// Only the light differs, so switching reloads nothing. The preset is
    /// always given, because an omitted one keeps the previous value.
    static func style(isDark: Bool) -> MapStyle {
        MapStyle(uri: styleURI, configuration: ["lightPreset": isDark ? "night" : "day"])
    }
}
