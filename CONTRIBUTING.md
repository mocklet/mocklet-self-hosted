# Contributing

Thanks for helping improve the Mocklet self-hosted deployment files.

## Where to report

- **Bugs in installation or deployment files** (Compose, Helm, Nomad, guides): open an issue
  here, on GitLab or GitHub — we answer in both places. Use the "Bug report" template.
- **Bugs in Mocklet itself** (web UI, API, mocks): also welcome here; we will move them to
  the right tracker.
- **Security problems:** do not open a public issue. Open a confidential issue on GitLab
  (tick "This issue is confidential"); a full `SECURITY.md` comes with the first release.

## Changes

1. Open an issue first for anything larger than a typo, so we can agree on the approach.
2. Keep changes focused; one topic per merge request / pull request.
3. Update the guide in `docs/` when you change a deployment file, so the two stay in step.
4. Commands in the guides will run in CI. Until then, run every command you change yourself.

Merge requests on GitLab are preferred. Pull requests on GitHub are accepted too: GitHub is
a mirror, so we apply them on GitLab and close the pull request with a link.

## License of contributions

By contributing you agree that your contribution is licensed under the Apache License 2.0,
the license of this repository (see section 5 of `LICENSE`). Contributions to this
repository never change the license of the Mocklet server image (see `EULA.md`).
