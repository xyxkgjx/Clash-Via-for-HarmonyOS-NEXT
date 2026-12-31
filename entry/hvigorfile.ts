import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import type { HvigorPlugin } from '@ohos/hvigor';
import { spawn } from 'child_process';
import { existsSync } from 'fs';
import { dirname, join, resolve } from 'path';
import { createInterface } from 'readline';

// One dependency for the whole module, before Ninja starts its per-ABI builds.
const viaCore: HvigorPlugin = {
  pluginId: 'via.prepareCore',
  apply(node) {
    if (process.platform !== 'win32') {
      return; // Keep manual native builds on other hosts unchanged.
    }
    const root = dirname(node.getNodeDir().getPath());
    node.registerTask({
      name: 'prepareViaCore',
      postDependencies: ['default@BuildNativeWithNinja'],
      run: () => new Promise<void>((done, fail) => {
        const env = { ...process.env };
        // A daemon started from PowerShell 7 can pass incompatible modules to Windows PowerShell.
        for (const key of Object.keys(env)) {
          if (key.toUpperCase() === 'PSMODULEPATH') delete env[key];
        }
        const sdk = resolve(dirname(process.execPath), '../../sdk');
        if (!env.DEVECO_SDK_HOME && existsSync(join(sdk, 'default/openharmony/native'))) {
          env.DEVECO_SDK_HOME = sdk;
        }
        const script = join(root, 'core/scripts/build-core-ohos.ps1');
        const child = spawn('powershell.exe', [
          '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
          '-File', script, '-Arch', 'all', '-Incremental'
        ], { cwd: root, env, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
        for (const stream of [child.stdout, child.stderr]) {
          createInterface({ input: stream }).on('line', line => console.log('[ViaCore] ' + line));
        }
        child.on('error', fail);
        child.on('close', code => {
          if (code === 0) {
            done();
          } else {
            fail(new Error('Native core preparation failed. See [ViaCore] above and docs/BUILD.md.'));
          }
        });
      })
    });
  }
};

export default {
  system: hapTasks,
  plugins: [viaCore]
}
