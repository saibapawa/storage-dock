# Contributing

Thanks for helping. Bug reports, ideas and fixes are all welcome.

1. For anything big, open an issue first so we can agree on it before you build it.
2. Fork and clone the repository, then turn on the commit checks once:
   `git config core.hooksPath scripts/hooks`. They need `brew install gitleaks zstd`, and look for
   secrets and personal details before each commit.
3. Make your change with tests. `swift test` and `./build.sh` must both pass.
4. If it changes how the dock looks, redraw the README pictures from sample data:
   `./StorageDock.app/Contents/MacOS/StorageDock --render docs/images`. Never post a screenshot of
   your own files.
5. Use your GitHub private email for commits (GitHub → Settings → Emails → **Keep my email
   addresses private**).
6. Open a pull request saying what changed and why. The maintainer approves every change before
   it's merged.

Keep people's files safe: StorageDock only ever moves things to the Trash, after asking.

By contributing you agree your work is released under the [MIT license](LICENSE), and to follow the
[code of conduct](CODE_OF_CONDUCT.md).
