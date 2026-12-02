# Upgrading to v3

## GitHub Action

If you're coming from `@v1`, replace `fail-on-updates: true` with
`fail-on: true` or `fail-on: any` to keep failing the action when updates
are found. See the [v2 upgrade guide](https://hbmartin.github.io/github-action-spm_version_updates/action/file.upgrading-to-v2.html)
for the other changes that apply when upgrading directly to v3.

With the default `setup-ruby: true`, v3 puts Ruby 3.4 first on `PATH` for the
rest of the job. In v2.0.0 the action selected Ruby 3.3. If a job installs its
gems under Ruby 3.3 before calling the action, later commands such as
`bundle exec fastlane` can fail because Ruby 3.4 uses a different bundle.

Run the action in a separate job or restore your original Ruby and Bundler
settings after the last action invocation that reuses the installed bundle.
If you switch Ruby earlier, enable `setup-ruby` on the next invocation.
The `@v2` tag stays on a release with the Ruby 3.3 default.

## Ruby gems

The v3 releases of `spm_version_updates` and `danger-spm_version_updates`
require Ruby 3.3 or newer. If your project still uses Ruby 3.2, keep both
gems on a compatible v2 release until you can upgrade Ruby.
