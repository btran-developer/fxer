import Foundation

/// Why something could not be fetched, in words for the person. What git itself said is not shown, because an address in it can hold a password.
public enum FetchProblem: Error, Equatable, Sendable {
    case stopped
    /// The remote is reached in a way that FXer doesn't take, or isn't there any more.
    case address(remote: String)
    case noNetwork(host: String)
    case noSignIn(remote: String)
    /// ssh has never seen this server. `login` is for the command to try.
    case unknownHost(host: String, login: String, port: String?)
    case hostChanged(host: String)
    case noRequest(title: String, remote: String)
    case noTarget(branch: String, remote: String)
    case noRepository(remote: String)
    case diskFull
    /// Something is missing that git needs to build upon. Trying from the beginning can help.
    case incomplete
    case other(remote: String)

    /// Reads what git and ssh say in English.
    init(errors: String, remote: String, place: RemoteAddress) {
        func says(_ words: String...) -> Bool { words.contains { errors.range(of: $0, options: .caseInsensitive) != nil } }
        self = if says("REMOTE HOST IDENTIFICATION HAS CHANGED") { .hostChanged(host: place.host) }
        else if says("Host key verification failed", "No ED25519 host key is known", "authenticity of host") { .unknownHost(host: place.host, login: place.login ?? place.host, port: place.port) }
        else if says("No space left on device") { .diskFull }
        else if says("unresolved delta", "bad object", "did not send all necessary objects", "missing blob", "missing tree", "missing commit", "unable to read tree", "Could not read from repository object", "not our ref", "unable to find") { .incomplete }
        else if says("Could not resolve host", "Failed to connect", "Couldn't connect", "Connection refused", "Connection timed out", "Operation timed out", "Network is unreachable", "No route to host", "Connection reset",
                     "Operation too slow", "Connection closed by", "SSL_ERROR_SYSCALL", "nodename nor servname") { .noNetwork(host: place.host) }
        else if says("Permission denied", "Authentication failed", "could not read Username", "could not read Password", "terminal prompts disabled", "Access denied", "error: 401", "error: 403", "Too many authentication failures") { .noSignIn(remote: remote) }
        else if says("Repository not found", "error: 404", "does not appear to be a git repository", "could not be found", "repository '", "project you were looking for") { .noRepository(remote: remote) }
        else { .other(remote: remote) }
    }

    public var title: String {
        switch self {
        case .stopped: "Fetching was stopped"
        case .address: "FXer doesn’t fetch from there"
        case .noNetwork(let host): "Can’t reach \(host)"
        case .noSignIn: "Git couldn’t sign in"
        case .unknownHost(let host, _, _): "This Mac doesn’t know \(host) yet"
        case .hostChanged(let host): "\(host) isn’t who it was before"
        case .noRequest(let title, let remote): "No \(title) on \(remote)"
        case .noTarget(let branch, let remote): "No branch “\(branch)” on \(remote)"
        case .noRepository: "The project wasn’t found"
        case .diskFull: "The disk is full"
        case .incomplete: "Something is missing in what was fetched"
        case .other: "Git couldn’t fetch it"
        }
    }

    public var text: String {
        switch self {
        case .stopped: "Nothing was changed."
        case .address(let remote): "FXer fetches only by https or ssh, and \(remote) is reached another way."
        case .noNetwork: "Check your connection, and the VPN if it needs one."
        case .noSignIn: "Git fetches with the sign-in it already has on this Mac, and that wasn’t enough. In a terminal, this says more:"
        case .unknownHost: "ssh asks once whether you trust a new server. Connect to it in a terminal, and compare what it shows with what the server’s owner says:"
        case .hostChanged: "Its key is another one than last time. Ask whoever runs it before you go on. FXer fetched nothing."
        case .noRequest: "Check the number. It can also be one that you may not see."
        case .noTarget: "Choose another branch that it goes into."
        case .noRepository(let remote): "What \(remote) points to was moved or deleted, or you may not see it. In a terminal, this says more:"
        case .diskFull: "Make some room and try again."
        case .incomplete: "Try again. FXer begins anew then."
        case .other: "In a terminal, this says why:"
        }
    }

    /// To try in a terminal. It never holds an address, because that can hold a password.
    public var command: String? {
        switch self {
        case .noSignIn(let remote), .noRepository(let remote), .other(let remote): "git ls-remote " + (remote.hasPrefix("-") ? "-- " : "") + PathFormats.quote(remote)
        case .unknownHost(_, let login, let port): "ssh -T " + (port.map { "-p \($0) " } ?? "") + PathFormats.quote(login)
        default: nil
        }
    }

    /// Whether the same again could go better.
    public var canTryAgain: Bool { switch self { case .address, .hostChanged, .noTarget: false; default: true } }
}
