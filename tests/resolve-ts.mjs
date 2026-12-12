export async function resolve(specifier, context, nextResolve) {
  if (specifier.startsWith('.') && !/\.[cm]?[jt]s$/.test(specifier)) {
    try {
      return await nextResolve(specifier + '.ts', context);
    } catch (error) {
      // fall through to the default resolution
    }
  }
  return nextResolve(specifier, context);
}
