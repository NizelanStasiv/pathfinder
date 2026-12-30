//
//  AuthenticationError.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import AuthenticationServices
import FirebaseAuth
import FirebaseFirestore
import Foundation
import GoogleSignIn

nonisolated enum AuthenticationError: Error, Equatable {
    case cancelled
    case notConfigured
    case network
    case accountExistsWithDifferentProvider
    /// Re-authentication used another account than the signed-in one.
    case accountMismatch
    case unknown

    /// Maps any error from the sign-in SDKs. Wrapped errors are inspected
    /// too, because Google reports connectivity failures as underlying errors.
    init(_ error: any Error) {
        if let error = error as? AuthenticationError {
            self = error
        } else if error is CancellationError {
            self = .cancelled
        } else {
            self = Self.map(error as NSError)
        }
    }

    private static func map(_ error: NSError) -> AuthenticationError {
        switch (error.domain, error.code) {
        case (ASAuthorizationError.errorDomain, ASAuthorizationError.Code.canceled.rawValue),
             (kGIDSignInErrorDomain, GIDSignInError.Code.canceled.rawValue),
             (AuthErrorDomain, AuthErrorCode.webContextCancelled.rawValue),
             (NSURLErrorDomain, NSURLErrorCancelled):
            return .cancelled
        case (AuthErrorDomain, AuthErrorCode.operationNotAllowed.rawValue),
             (AuthErrorDomain, AuthErrorCode.invalidAPIKey.rawValue),
             (AuthErrorDomain, AuthErrorCode.appNotAuthorized.rawValue):
            return .notConfigured
        case (AuthErrorDomain, AuthErrorCode.networkError.rawValue),
             (NSURLErrorDomain, _),
             (FirestoreErrorDomain, FirestoreErrorCode.unavailable.rawValue),
             (FirestoreErrorDomain, FirestoreErrorCode.deadlineExceeded.rawValue):
            return .network
        case (AuthErrorDomain, AuthErrorCode.accountExistsWithDifferentCredential.rawValue),
             (AuthErrorDomain, AuthErrorCode.emailAlreadyInUse.rawValue):
            return .accountExistsWithDifferentProvider
        case (AuthErrorDomain, AuthErrorCode.userMismatch.rawValue):
            return .accountMismatch
        default:
            guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else {
                return .unknown
            }
            return map(underlying)
        }
    }
}
