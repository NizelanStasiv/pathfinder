//
//  MainOverlayLayout.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import CoreGraphics

/// How the main screen arranges its overlays. Decided from the container's
/// size alone, which does not depend on the decision, so it cannot oscillate.
nonisolated struct MainOverlayLayout: Equatable, Sendable {
    let containerSize: CGSize
    let isVerticallyCompact: Bool

    /// Where the map controls and the panel do not fit one above the other.
    private var isShort: Bool {
        isVerticallyCompact || containerSize.height < 450
    }

    /// `true` if the panel is at the leading side, with the map next to it.
    var isPanelDocked: Bool {
        // In a wide window a centred panel would cover the middle of the map.
        containerSize.height > 0 && (isShort || containerSize.isWideWindow)
    }

    /// Under half of the width, but not too narrow to read in a small window.
    var dockedPanelWidth: CGFloat {
        let controls = MapControlButtons.buttonSize + 8
        let narrowest = min(260, max(containerSize.width - 24 - controls, 0))
        return max(min(containerSize.width * 0.45, 380), narrowest)
    }

    /// In a wide window that is also tall, the history stays in the trailing half.
    private var isTallAndWide: Bool {
        isPanelDocked && !isShort
    }

    var historyMaxWidth: CGFloat {
        isTallAndWide ? min(360, containerSize.width / 2 - 12) : 560
    }

    /// The history covers less of the map there, so it may be taller.
    var historyMaxHeight: CGFloat {
        containerSize.height * (isTallAndWide ? 0.7 : 0.5)
    }

    /// A docked panel gets all the room below the top bar, as a share of a short
    /// window would hide most of the content.
    func panelHeightLimit(topHeight: CGFloat) -> CGFloat {
        isPanelDocked ? containerSize.height - topHeight - 16 : containerSize.height * 0.45
    }
}
