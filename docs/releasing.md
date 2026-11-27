# Release a version

Update the version and build number in `Info.plist`. Run the checks in the macOS build workflow and review the app locally before tagging the commit.

```sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
git tag -a "v$version" -m "Codex Meter $version"
./scripts/package.sh
git archive --format=tar --prefix="codex-meter-$version/" "v$version" | gzip -n > "dist/Codex-Meter-$version-source.tar.gz"
(cd dist && shasum -a 256 Codex-Meter.dmg "Codex-Meter-$version-source.tar.gz" > SHA256SUMS)
```

Push the commit and tag. Attach the DMG, source archive, and SHA256SUMS to the GitHub release. Keep the DMG filename stable for the README download link. The build signs ad hoc. Describe the signing status accurately in the release notes.

Update the source URL and checksum in the [Homebrew tap](https://github.com/ensomniac/homebrew-tap). Verify the published download against its checksum and install the formula from its full tap name.
