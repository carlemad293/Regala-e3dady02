// Overrides the dashboard-installed `netlify-plugin-flutter`, which git-clones the
// unpinned Flutter stable branch on every build. The build command in netlify.toml
// downloads a pinned Flutter release archive instead, so this plugin does nothing.
export const onPreBuild = function () {
  console.log('Flutter SDK is installed by the build command in netlify.toml (pinned release archive).')
}
