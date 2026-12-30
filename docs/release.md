# Releasing FXer

One command, a merge and a yes:

    scripts/ship.sh

1. **The number.** It raises the version by what the commits say, and opens a pull request `chore(release): …` with it. Merge that when its checks have passed, then `git pull`. When a pull request has raised the number already, this step falls away.
2. **The draft.** The same command, run again, runs the checks that are still missing, builds and signs the app, makes the download and the signed feed, and saves all of it as a draft on GitHub that only you can see.
   It downloads the draft again to compare it, shows what people will read, and asks.
3. **After a yes** it gives the version its tag, publishes, looks whether the feed is the new one, and tells Homebrew.

It never pushes to `main`, so it also works while GitHub refuses whatever hasn't passed its checks, from the owner, too. It refuses to build anything that isn't in `main`.

What no test can try, such as a real mouse, an external disk or iCloud, is in the [checklist](daily-use-checklist.md). Before a release, go through what belongs to the changes.

Without anybody at the keyboard it stops at the draft. `scripts/ship.sh --publish` goes on from there, and refuses when anything was committed since.
`scripts/ship.sh --trial` makes everything with a throwaway key, sends nothing and changes nothing.

## Once, before the first version

1. The repository in `DOWNLOADS` of `scripts/ship.conf` must be public. The script refuses before it does anything else.
2. `scripts/ship.sh --make-key`, and its public half goes into `scripts/ship.conf`.
3. A public repository `homebrew-tap` for the entry in Homebrew. Without it everything else works. Leave `TAP` empty to do without.
4. In a password manager, because neither can be replaced for people who have FXer:
   - the private key for updates. Without it no copy can be updated again.
   - `fxer.keychain-db` and `password`, the certificate that signs FXer. With another one, everyone has to allow their folders again. This one ends in December 2036.
5. `gh auth login`, once per Mac.

## The certificate

It is in the login keychain. `scripts/signing-setup.sh` moves it there from its old folder, and `scripts/signing-setup.sh FILE` brings it to another Mac from the saved `fxer.keychain-db`. Both prove that it is the same one.
Its owner runs it at the Mac, because macOS asks:

1. whether `security` may export the key, only while moving it. The password is `fxer`: that of a temporary copy.
2. whether `codesign` may use the key. The password is that of the Mac. **Always Allow** settles it for later builds, **Allow** asks again each time. A build signs four parts.

**What this protects:** the key can't be exported from there any more, not even by its owner. So the saved pair is the only way to another Mac.
**What it doesn't:** after **Always Allow**, any program of the same user can ask `codesign` to sign with it.

When all is proven and the pair is saved, move the old folder to the Trash. As long as it is there, any program can copy the key.

## How people get it

- **By download:** they open `FXer.dmg`, and macOS makes them allow it once. `scripts/first-open.txt` is beside the app and says how.
- **By Homebrew:** `brew install --cask btran-developer/tap/fxer`. It takes off the mark that makes macOS stop the app, and says so.
  In a terminal Homebrew first asks whether to trust FXer's entry. After a mere `brew tap`, the short name `fxer` is refused until somebody trusts it, so always give the full name.
- **Later versions:** Sparkle looks once a week, and puts the new one in when FXer quits. Only a copy made by `ship.sh` knows where to look.

It runs on Macs with Apple silicon only.

## On the Mac where it is made

`scripts/ship.sh` installs nothing. `scripts/install.sh VERSION` puts the same app into daily use, when its owner says so, and keeps the one before it as a backup.
An app that was installed from there knows where to look, and gets the versions after it like everybody else's. One from `scripts/release.sh` alone doesn't.

## When the updater, the signing or Sparkle changed

`scripts/rehearse.sh` updates a made-up old FXer for real, from this Mac, and offers it one from a stranger, which must be refused. It opens a window, so agree on a moment first.

## For another app

Copy `scripts/ship.sh`, `scripts/ship-test.sh` and `scripts/first-open.txt` as they are, and write a `scripts/ship.conf`. The app has to bring Sparkle, and take its address and public key from there when it is built.
