import Foundation

/// What the bars and messages of a window ask for. The window does it, and whoever asks needn't know the window: the request finds its way up from the keyboard.
@objc protocol ReviewActions {
    func keepTrack(_ sender: Any?)
    func stopKeepingTrack(_ sender: Any?)
    func markSeen(_ sender: Any?)
    func markAllSeen(_ sender: Any?)
    func takeBackSeen(_ sender: Any?)
    func copyComments(_ sender: Any?)
    func settleComments(_ sender: Any?)
    func settleAllAnswered(_ sender: Any?)
    func chooseBranch(_ sender: Any?)
    func chooseTarget(_ sender: Any?)
    func fetchReviewAgain(_ sender: Any?)
    func stopFetching(_ sender: Any?)
    func removeComments(_ sender: Any?)
}
