import UIKit

/// Runs the Sign in with Vercel dance on the phone: PKCE request → system
/// browser → loopback callback → token exchange → team list.
@MainActor
enum VercelSignIn {
  struct Result {
    var credential: VercelCredential
    var teams: [VercelTeam]
  }

  static func run() async throws -> Result {
    let authorization = VercelOAuth.makeAuthorization()
    let listener = try OAuthLoopbackListener(port: VercelOAuth.loopbackPort)
    let waiting = Task { try await listener.waitForCode(expectedState: authorization.state) }
    let opened = await UIApplication.shared.open(authorization.url)
    guard opened else {
      listener.cancel()
      throw VercelOAuthError.message("Couldn’t open the browser for Vercel sign-in.")
    }
    let code = try await waiting.value
    let tokens = try await VercelOAuth.exchange(code: code, codeVerifier: authorization.codeVerifier)
    let teams = try await VercelOAuth.teams(accessToken: tokens.access_token)
    let credential = VercelCredential(
      kind: .oauth,
      accessToken: tokens.access_token,
      refreshToken: tokens.refresh_token,
      expiresAt: Date().addingTimeInterval(tokens.expires_in ?? 3600)
    )
    return Result(credential: credential, teams: teams)
  }
}
