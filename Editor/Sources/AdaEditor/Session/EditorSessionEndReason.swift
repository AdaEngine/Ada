//
//  EditorSessionEndReason.swift
//  AdaEditor
//

import Foundation

/// Why a session ended or could not start. Every case has its own message for the
/// participant (spec 021, FR-015); none is collapsed into a generic failure.
enum EditorSessionEndReason: Equatable, Sendable {
    /// The participant left.
    case left
    /// The host ended the session, closed Studio or switched projects.
    case hostLeft
    /// The host removed this guest.
    case removed
    /// The host declined the join request.
    case declined
    /// The session reached its time limit.
    case expired
    /// The session already has the maximum number of participants.
    case full
    /// The connection to the relay was lost.
    case connectionLost
    /// A participant sent data that failed validation.
    case invalidData
    /// The relay refused the request or Cloud sessions are not enabled.
    case relayUnavailable
    /// There is no signed-in Cloud account.
    case notSignedIn
    /// No session has this code.
    case noSessionWithCode
    /// The temporary folder could not be created or written.
    case diskFull
}
