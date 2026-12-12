import { register } from 'node:module';

// Lets Node resolve the extension-less relative imports used by the ArkTS sources.
register('./resolve-ts.mjs', import.meta.url);
