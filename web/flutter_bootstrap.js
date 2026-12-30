{{flutter_js}}
{{flutter_build_config}}

const version = window.ruangHadirBuild;
if (version) {
  for (const build of _flutter.buildConfig.builds) {
    if (build.mainJsPath) {
      build.mainJsPath += '?v=' + encodeURIComponent(version);
    }
  }
}
const config = {
  canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href,
};
_flutter.loader.load({
  config,
  onEntrypointLoaded: async (engineInitializer) => {
    try {
      const appRunner = await engineInitializer.initializeEngine(config);
      await appRunner.runApp();
    } catch (error) {
      window.semarStartupFailed(error);
    }
  },
}).catch(window.semarStartupFailed);