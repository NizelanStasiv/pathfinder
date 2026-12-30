//
//  ActiveWindow.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import UIKit

/// The window that system sign-in sheets are presented from.
enum ActiveWindow {
    static var current: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .keyWindow
    }

    static var topViewController: UIViewController? {
        var controller = current?.rootViewController
        // A closing controller, such as a confirmation alert, cannot present.
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}
